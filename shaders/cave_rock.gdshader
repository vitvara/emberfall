shader_type spatial;
render_mode cull_back;
// The dungeon cave (scripts/world/dungeon_world.gd, H11): one material for the floor, the walls and the
// boulders, so the floor runs into the wall's foot without a seam. Projected triplanar in WORLD space (the
// shell meshes are built in place; boulder instances keep the pattern continuous across them).
//   flat and low   worn dirt (soft mottle at two scales) with smooth patches of trodden stone
//   steep or high  layered rock (crag tone + strata bands + a little damp moss low down)
//   up high        fades to black between fade_lo and fade_hi: the overhangs and ceiling masses sink into the
//                  dark, so no top edge ever shows against the black background

uniform sampler2D rock_tone : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_tone : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 r0 : source_color;
uniform vec3 r1 : source_color;
uniform vec3 r2 : source_color;
uniform vec3 r3 : source_color;
uniform float r_lo = 0.0;
uniform float r_hi = 3.0;
uniform vec3 d0 : source_color;
uniform vec3 d1 : source_color;
uniform vec3 d2 : source_color;
uniform vec3 d3 : source_color;
uniform float d_lo = 0.0;
uniform float d_hi = 2.6;
uniform float rock_dark = 0.75;
uniform float dirt_dark = 1.0;
uniform float desat = 0.3;
uniform vec3 moss_col : source_color = vec3(0.1, 0.15, 0.09);
uniform float fade_lo = 5.0;
uniform float fade_hi = 11.5;

varying vec3 wpos;
varying vec3 wnrm;

vec3 ramp(float x, vec3 a, vec3 b, vec3 c, vec3 d) {
	return x < 1.0 ? mix(a, b, x) : (x < 2.0 ? mix(b, c, x - 1.0) : mix(c, d, x - 2.0));
}

float tri(sampler2D t, vec3 p, vec3 w, float s) {
	return texture(t, p.zy * s).r * w.x + texture(t, p.xz * s).r * w.y + texture(t, p.xy * s).r * w.z;
}

vec3 tri_n(sampler2D t, vec3 p, vec3 w, float s) {
	return texture(t, p.zy * s).rgb * w.x + texture(t, p.xz * s).rgb * w.y + texture(t, p.xy * s).rgb * w.z;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 w = pow(abs(wnrm), vec3(4.0));
	w /= (w.x + w.y + w.z + 0.0001);
	// Rock: two scales of the crag tone, strata bands that wander with the big tone, damp moss low down
	float t = tri(rock_tone, wpos, w, 0.3);
	float tb = tri(rock_tone, wpos * 0.23 + vec3(5.3), w, 0.3);
	vec3 rock = ramp(clamp(mix(r_lo, r_hi, clamp(t * 0.65 + tb * 0.35, 0.0, 1.0)), 0.0, 3.0), r0, r1, r2, r3);
	float band = sin(wpos.y * 2.1 + tb * 5.0);
	rock *= 0.8 + 0.2 * band + 0.12 * smoothstep(0.6, 1.0, band);
	float wet = smoothstep(0.5, 0.75, tb * 0.7 + 0.45 * (1.0 - clamp((wpos.y - 0.5) * 0.35, 0.0, 1.0)));
	rock = mix(rock, moss_col * (0.6 + 0.7 * t), wet * 0.55);
	rock *= rock_dark;
	// Floor: soft dirt in two scales, worn smooth stone patches where the big tone is high
	float fd = tri(dirt_tone, wpos, w, 0.45) * 0.55 + tri(dirt_tone, wpos * 0.17 + vec3(3.1), w, 0.45) * 0.45;
	vec3 dirt = ramp(clamp(mix(d_lo, d_hi, clamp(fd, 0.0, 1.0)), 0.0, 3.0), d0, d1, d2, d3);
	float slab = smoothstep(0.5, 0.72, tri(dirt_tone, wpos * 0.045 + vec3(1.7), w, 1.0));
	vec3 worn = ramp(clamp(mix(r_lo, r_hi, 0.3 + 0.25 * t + 0.2 * fd), 0.0, 3.0), r0, r1, r2, r3);
	dirt = mix(dirt, worn, slab * 0.6) * dirt_dark * mix(0.6, 1.0, COLOR.r);
	// Floor where it is flat and low; the fillet up into the wall turns to rock as it steepens
	float flo = smoothstep(0.62, 0.9, wnrm.y) * (1.0 - smoothstep(0.5, 1.6, wpos.y));
	vec3 a = mix(rock, dirt, flo);
	float lum = dot(a, vec3(0.3, 0.59, 0.11));
	a = mix(a, vec3(lum), desat * (1.0 - 0.5 * flo));
	a *= 1.0 - smoothstep(fade_lo, fade_hi, wpos.y);
	ALBEDO = a;
	vec3 nr = tri_n(rock_nrm, wpos, w, 0.3);
	vec3 nd = tri_n(dirt_nrm, wpos, w, 0.45);
	NORMAL_MAP = mix(nr, mix(nd, nr, slab * 0.5), flo);
	NORMAL_MAP_DEPTH = mix(0.9, 0.4, flo);
	ROUGHNESS = mix(0.9, 0.75, flo * slab);
	SPECULAR = 0.3;
}
