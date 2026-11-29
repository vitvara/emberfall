shader_type spatial;
render_mode cull_disabled, depth_draw_never, specular_schlick_ggx;
// The prologue's rivers (PrologueWorld): a ribbon along each river, painted like the sea. Clear over the
// shallow gravel beds, deepening in the deep one; ripples that flow downstream (UV.y runs with the
// current, in metres), a ragged foam line where it laps the banks, faster water mid-stream.
//   UV.x = 0..1 across the ribbon, UV.y = metres downstream

uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 shallow : source_color = vec3(0.42, 0.78, 0.72);
uniform vec3 deep : source_color = vec3(0.08, 0.32, 0.42);
uniform vec3 foam_color : source_color = vec3(0.95, 0.98, 0.95);
uniform float speed = 1.4;        // metres per second mid-stream
uniform float width = 8.0;        // ribbon width (m), for round ripples

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	v.xyz /= v.w;
	vec3 bed = (INV_VIEW_MATRIX * vec4(v.xyz, 1.0)).xyz;
	float down = max(wpos.y - bed.y, 0.0);
	float mid = 1.0 - abs(UV.x * 2.0 - 1.0);              // 0 at the banks, 1 mid-stream
	float flow = TIME * speed * (0.45 + 0.55 * mid);
	vec2 uv = vec2(UV.x * width, UV.y - flow);
	float n1 = texture(noise_tex, uv * vec2(0.09, 0.05)).r;
	float n2 = texture(noise_tex, uv * vec2(0.21, 0.12) + vec2(0.3, -TIME * 0.05)).r;
	float n3 = texture(noise_tex, uv * vec2(0.5, 0.3)).r;
	vec2 slope = vec2(n1 - texture(noise_tex, uv * vec2(0.09, 0.05) + vec2(0.01, 0.0)).r,
		n2 - texture(noise_tex, uv * vec2(0.21, 0.12) + vec2(0.3, 0.01 - TIME * 0.05)).r) * 16.0;
	vec3 col = mix(shallow, deep, smoothstep(0.15, 2.2, down));
	col *= 0.92 + 0.16 * (n2 * 0.6 + n3 * 0.4);
	// Foam: along the banks, and streaks where the current runs fast
	float edge = (1.0 - smoothstep(0.0, 0.07 + 0.1 * n3, down)) * (0.7 + 0.3 * n2);
	float streak = smoothstep(0.68, 0.8, n3) * mid * 0.35;
	float foam = clamp(edge + streak, 0.0, 1.0);
	ALBEDO = mix(col, foam_color, foam);
	ALPHA = clamp(mix(0.45, 0.94, smoothstep(0.0, 2.0, down)) + foam, 0.0, 1.0) * smoothstep(0.0, 0.06, min(UV.x, 1.0 - UV.x) * 2.0 + 0.02);
	ROUGHNESS = mix(0.05, 0.6, foam);
	SPECULAR = 0.55;
	NORMAL_MAP = normalize(vec3(slope.x * 0.5 + 0.5, slope.y * 0.5 + 0.5, 1.0));
	NORMAL_MAP_DEPTH = 0.6;
}
