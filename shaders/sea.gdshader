shader_type spatial;
render_mode cull_disabled, depth_draw_never, specular_schlick_ggx;
// The sea round the island, painted rather than realistic: clear turquoise over the sand, deepening to
// blue-green and then deep blue further out (from how much water lies over the sea floor: the depth
// buffer). Long soft swells (a few directional waves summed, their slopes worked out exactly: smooth
// light, no blotches), fine ripples on top near the camera, lines of surf rolling in toward the beach,
// and a wash that runs up and down the sand. The water thins to nothing at the waterline, so the shore
// is a soft edge instead of the terrain's polygons. A bow wave and wake where heroes wade
// (water_ripples.gdshaderinc).

#include "res://shaders/water_ripples.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 shallow : source_color = vec3(0.42, 0.82, 0.76);
uniform vec3 mid : source_color = vec3(0.13, 0.56, 0.62);
uniform vec3 deep : source_color = vec3(0.06, 0.27, 0.45);
uniform vec3 foam_color : source_color = vec3(0.93, 0.96, 0.93);
uniform vec4 hole = vec4(0.0);   // world x0, z0, x1, z1: no sea in here (the lava)
uniform float swell = 0.16;      // swell steepness
uniform float surf_speed = 0.16; // surf lines per second rolling in

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// One directional swell's slope (d height / d x, d height / d z): dir, wavelength (m), speed (m/s)
vec2 swell_slope(vec2 p, vec2 dir, float wl, float spd, float t) {
	float k = 6.2832 / wl;
	return dir * k * cos(dot(p, dir) * k - t * spd * k) / k;   // (amplitude ∝ wavelength: same steepness)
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
	vec2 uv = wpos.xz;
	float n1 = texture(noise_tex, uv * 0.012 + vec2(TIME * 0.004, TIME * 0.003)).r;
	float n3 = texture(noise_tex, uv * 0.07 + vec2(TIME * 0.012, TIME * 0.009)).r;

	// Swells: four long waves from roughly the same quarter, broken up a little by noise
	vec2 s = swell_slope(uv, normalize(vec2(0.8, 0.6)), 13.0, 1.6, TIME);
	s += swell_slope(uv, normalize(vec2(0.5, 0.9)), 8.5, 1.3, TIME) * 0.8;
	s += swell_slope(uv, normalize(vec2(0.95, -0.2)), 5.5, 1.05, TIME) * 0.6;
	s += swell_slope(uv + n1 * 6.0, normalize(vec2(-0.3, 1.0)), 3.2, 0.8, TIME) * 0.45;
	s *= swell * (0.75 + 0.5 * n1);
	// Fine ripples near the camera (two drifting layers of the normal texture)
	float near = 1.0 - smoothstep(40.0, 90.0, -VERTEX.z);
	if (near > 0.0) {
		vec3 ra = texture(normal_tex, uv * 0.11 + vec2(TIME * 0.018, TIME * 0.011)).rgb * 2.0 - 1.0;
		vec3 rb = texture(normal_tex, uv * 0.17 - vec2(TIME * 0.013, -TIME * 0.016)).rgb * 2.0 - 1.0;
		s += (ra.xy + rb.xy) * 0.09 * near;
	}
	// Calmer in the shallows (the swell breaks into the surf)
	s *= mix(0.35, 1.0, smoothstep(0.2, 2.5, down));

	vec3 col = mix(shallow, mid, smoothstep(0.2, 2.2, down));
	col = mix(col, deep, smoothstep(2.0, 9.0, down));
	col *= 0.95 + 0.1 * n3;

	// Surf: soft lines that roll in toward the beach (their phase falls with depth as time goes on),
	// thinning and breaking up as they come in; a wash that runs up the sand and back
	float sp = down * 0.9 + TIME * surf_speed + n1 * 0.5;
	float line = smoothstep(0.84 + 0.1 * n3, 0.98, sin(sp * 6.2832) * 0.5 + 0.5);   // (frayed by the noise)
	float surf = line * smoothstep(1.3, 0.35, down) * smoothstep(0.02, 0.2, down) * (0.35 + 0.4 * n3);
	float wash = sin(TIME * 0.55 + n1 * 5.0) * 0.5 + 0.5;
	float edge = (1.0 - smoothstep(0.0, 0.07 + 0.12 * wash + 0.06 * n3, down)) * smoothstep(0.25, 0.6, n3 + 0.2);
	vec4 rip = hero_ripples(wpos, n3, TIME);
	s += rip.xy;
	col *= 1.0 + clamp(rip.w, -0.6, 0.8) * 0.28;   // (the heroes' wake: lighter crests, darker troughs)
	float foam = clamp(edge * 0.85 + surf + rip.z, 0.0, 1.0);

	vec3 n_world = normalize(vec3(-s.x, 1.0, -s.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	ALBEDO = mix(col, foam_color, foam);
	// Clear at the waterline (a soft shore), opaque out in the deep
	float body = mix(0.45, 0.96, smoothstep(0.0, 3.5, down)) * smoothstep(0.0, 0.18, down);
	ALPHA = clamp(body + foam * smoothstep(0.0, 0.04, down), 0.0, 1.0);
	ROUGHNESS = mix(0.2, 0.65, foam);
	SPECULAR = 0.35;
}
