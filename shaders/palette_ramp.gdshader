shader_type spatial;
render_mode cull_disabled;
// Palette-ramp material for generated buildings (scripts/procgen/building_gen.gd, docs/PROCGEN.md).
// The texture holds a TONE (0 dark .. 1 light, art/tex/building.py); the colour comes only from the
// settlement palette's 4-tone ramp (c0..c3), so nothing outside the palette is drawn. Blends happen
// only between neighbouring tones of the one ramp. Vertex colour R shifts the tone per vertex
// (0.5 = none): darker at a wall's foot, lighter at a roof's ridge, one house a shade off another.

uniform sampler2D tone_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 c0 : source_color;
uniform vec3 c1 : source_color;
uniform vec3 c2 : source_color;
uniform vec3 c3 : source_color;
uniform float lo = 0.0;          // ramp range the tone maps onto, in tones (0..3)
uniform float hi = 3.0;
uniform float normal_depth = 0.8;
uniform float emission = 0.0;    // window glow
uniform float shift_amount = 1.0;   // 0 for meshes without vertex colours (trees)
// Optional moss (tree bark): the texture's G channel masks a second ramp (the biome's foliage)
uniform float moss = 0.0;
uniform vec3 m0 : source_color;
uniform vec3 m1 : source_color;
uniform vec3 m2 : source_color;
uniform vec3 m3 : source_color;

void fragment() {
	vec4 tx = texture(tone_tex, UV);
	float t = tx.r + (COLOR.r - 0.5) * shift_amount;
	float x = clamp(mix(lo, hi, clamp(t, 0.0, 1.0)), 0.0, 3.0);
	vec3 a = x < 1.0 ? mix(c0, c1, x) : (x < 2.0 ? mix(c1, c2, x - 1.0) : mix(c2, c3, x - 2.0));
	if (moss > 0.0) {
		vec3 m = x < 1.0 ? mix(m0, m1, x) : (x < 2.0 ? mix(m1, m2, x - 1.0) : mix(m2, m3, x - 2.0));
		a = mix(a, m, smoothstep(0.35, 0.6, tx.g) * moss);
	}
	ALBEDO = a;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
	ROUGHNESS = 0.92;
	EMISSION = a * emission;
}
