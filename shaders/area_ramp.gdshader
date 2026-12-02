shader_type spatial;
render_mode cull_disabled;
// Corrupted-area material (scripts/world/area_dress.gd): the settlement palette ramp and painted tone texture of
// palette_ramp.gdshader (BuildingGen.materials), but projected triplanar from object space (boxes and cones
// without UVs, strokes at a fixed scale per metre), then darkened / desaturated and overgrown with a patchy
// mould (green-black on the granary's wood, none or ash-grey on the field's).

uniform sampler2D tone_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 c0 : source_color;
uniform vec3 c1 : source_color;
uniform vec3 c2 : source_color;
uniform vec3 c3 : source_color;
uniform float lo = 0.0;
uniform float hi = 3.0;
uniform float uv_scale = 0.5;      // texture repeats per metre
uniform float normal_depth = 0.6;
uniform float dark = 1.0;          // brightness multiplier
uniform float desat = 0.0;         // 0..1 towards grey
uniform vec3 mould_col : source_color = vec3(0.1, 0.16, 0.08);
uniform float mould = 0.0;         // how much mould overgrows (0 none)
// Per piece (GeometryInstance3D.set_instance_shader_parameter): shifts the projected texture so equal meshes
// don't show the same pattern, and shades the piece a little lighter or darker (DungeonGate's blocks).
instance uniform vec3 uv_shift = vec3(0.0);
instance uniform float tint = 1.0;

varying vec3 lpos;
varying vec3 lnrm;

void vertex() {
	lpos = VERTEX + uv_shift;
	lnrm = NORMAL;
}

void fragment() {
	vec3 w = pow(abs(lnrm), vec3(4.0));
	w /= (w.x + w.y + w.z + 0.0001);
	vec2 uvx = lpos.zy * uv_scale;
	vec2 uvy = lpos.xz * uv_scale;
	vec2 uvz = lpos.xy * uv_scale;
	float t = texture(tone_tex, uvx).r * w.x + texture(tone_tex, uvy).r * w.y + texture(tone_tex, uvz).r * w.z;
	float x = clamp(mix(lo, hi, clamp(t, 0.0, 1.0)), 0.0, 3.0);
	vec3 a = x < 1.0 ? mix(c0, c1, x) : (x < 2.0 ? mix(c1, c2, x - 1.0) : mix(c2, c3, x - 2.0));
	float lum = dot(a, vec3(0.3, 0.59, 0.11));
	a = mix(a, vec3(lum), desat) * dark * tint;
	if (mould > 0.0) {
		float n = texture(tone_tex, uvx * 0.37 + vec2(0.31)).r * w.x + texture(tone_tex, uvy * 0.37 + vec2(0.31)).r * w.y
			+ texture(tone_tex, uvz * 0.37 + vec2(0.31)).r * w.z;
		float m = smoothstep(0.45, 0.75, n * 0.8 + 0.4 * (1.0 - clamp(lpos.y * 0.3, 0.0, 1.0))) * mould;
		a = mix(a, mould_col * (0.6 + 0.8 * t), clamp(m, 0.0, 1.0));
	}
	ALBEDO = a;
	vec3 nm = texture(normal_tex, uvx).rgb * w.x + texture(normal_tex, uvy).rgb * w.y + texture(normal_tex, uvz).rgb * w.z;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = normal_depth;
	ROUGHNESS = 0.92;
}
