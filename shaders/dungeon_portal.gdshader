shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Dungeon portal (DungeonGate): a curtain of green energy filling a doorway. A ragged band of bright
// green burns along the frame, fading into a see-through dark core of slow swirling smoke with
// twinkling star specks and a few embers. Drawn on a quad (UV 0..1); `aspect` = quad width / height.
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform vec3 edge_color : source_color = vec3(0.62, 1.0, 0.32);
uniform vec3 mid_color : source_color = vec3(0.16, 0.72, 0.1);
uniform vec3 core_color : source_color = vec3(0.01, 0.05, 0.025);
uniform float glow = 1.7;
uniform float aspect = 1.08;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;
	float t = TIME;
	vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
	// distance in from the frame (quad heights)
	float e = min(min(uv.x, 1.0 - uv.x) * aspect, min(uv.y, 1.0 - uv.y));
	float n1 = texture(noise, uv * vec2(1.7, 1.4) + vec2(t * 0.03, -t * 0.06)).r;
	float n2 = texture(noise, uv * vec2(3.3, 2.9) + vec2(-t * 0.05, t * 0.04)).r;
	// slow swirl round the centre: the angle twists with the radius
	float r = length(p);
	float ang = atan(p.y, p.x) + t * 0.22 + 3.0 * (0.55 - r);
	vec2 sw = vec2(cos(ang), sin(ang)) * r;
	float s1 = texture(noise, sw * 1.6 + vec2(0.5, 0.5 + t * 0.015)).r;
	float smoke = smoothstep(0.35, 0.8, s1 * 0.7 + n2 * 0.4);
	// the burning border: a band that licks inward, wobbling with the noise
	float band = 0.05 + 0.06 * n1 + 0.025 * sin(t * 1.3 + uv.y * 9.0);
	float edge = 1.0 - smoothstep(0.0, band, e);
	float inner = smoothstep(0.03, 0.2, e + (n2 - 0.5) * 0.1);
	vec3 col = mix(edge_color, mid_color, smoothstep(0.0, band * 1.7, e));
	col = mix(col, core_color + mid_color * 0.14 * smoke, inner);
	// stars: twinkling specks drifting slowly up through the core; a few orange embers
	vec2 cell = (uv + vec2(0.0, -t * 0.012)) * vec2(64.0 * aspect, 64.0);
	vec2 id = floor(cell);
	float h = hash(id);
	float d = length(fract(cell) - 0.5);
	float star = step(0.95, h) * smoothstep(0.24, 0.0, d) * (0.45 + 0.55 * sin(t * (1.5 + h * 6.0) + h * 50.0));
	float ember = step(0.992, hash(id + 17.3)) * smoothstep(0.3, 0.0, d);
	col += (vec3(0.75, 1.0, 0.65) * max(star, 0.0) + vec3(1.0, 0.45, 0.1) * ember) * inner * 1.6;
	ALBEDO = col * glow;
	ALPHA = clamp(mix(0.58 + 0.25 * smoke, 0.96, edge) + max(star, 0.0) * 0.5 + ember * 0.6, 0.0, 1.0);
}
