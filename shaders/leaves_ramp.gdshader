// Palette version of leaves.gdshader for the fantasy trees (art/models/fantasy_trees.py): the leaf
// texture holds a grey TONE (art/tex/fantasy_trees.py) and the colour comes only from the biome palette's
// "foliage" ramp (c0..c3, scripts/procgen/palettes.gd), so one tree serves every biome. The crown's painted
// light (bright top, dark underside) and each tree's own shade shift the tone along the ramp.
// Otherwise as leaves.gdshader: leaf-clump cards with alpha cutout, both sides drawn with the
// card's own normals (they point out from the crown's centre, so the canopy shades as one soft mass),
// light shining through from behind, a slow crown sway plus leaf flutter, a per-tree tint, and a bright top /
// dark underside to each crown.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D leaves : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 c0 : source_color;
uniform vec3 c1 : source_color;
uniform vec3 c2 : source_color;
uniform vec3 c3 : source_color;
uniform float cut = 0.45;
uniform float wind = 1.0;
uniform vec2 top_bottom = vec2(1.2, 0.42);   // brightness of the crown's sunlit top / shaded underside

varying vec3 v_n;
varying vec3 v_tint;
varying float v_shade;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	vec3 org = MODEL_MATRIX[3].xyz;   // (the tree's position: its instance transform)
	float h = clamp((VERTEX.y - 4.0) / 10.0, 0.0, 1.0);
	float ph = dot(org.xz, vec2(0.11, 0.07));
	float t = TIME * wind;
	vec3 sway = vec3(sin(t * 0.8 + ph), 0.0, cos(t * 0.63 + ph * 1.3)) * 0.16 * h;
	float flutter = sin(t * 2.7 + dot(VERTEX, vec3(1.7, 2.3, 1.1))) * 0.06;
	VERTEX += sway + NORMAL * flutter;
	v_n = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	// Painted light: the top of the crown bright, its underside deep green (card normals point out from
	// the crown, so NORMAL.y says top or bottom; height lifts the whole upper crown, e.g. a pine's tip)
	float up = smoothstep(-0.55, 0.8, NORMAL.y);
	float high = clamp((VERTEX.y - 2.5) / 11.0, 0.0, 1.0);
	v_shade = mix(top_bottom.y, top_bottom.x, clamp(up * 0.7 + high * 0.45, 0.0, 1.0));
	v_tint = vec3(hash(org.xz) * 0.12 - 0.06, 0.0, 0.0);   // (x: this tree's tone shift)
}

void fragment() {
	vec4 c = texture(leaves, UV);
	float t = clamp(c.r + (v_shade - 0.85) * 0.55 + v_tint.x, 0.0, 1.0) * 3.0;
	ALBEDO = t < 1.0 ? mix(c0, c1, t) : (t < 2.0 ? mix(c1, c2, t - 1.0) : mix(c2, c3, t - 2.0));
	ALPHA = c.a;
	// Cards dissolve when the camera is right inside them, or sees them edge-on (smeared leaves)
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	float facing = abs(dot(face, normalize(VERTEX)));
	float near = smoothstep(1.5, 5.0, length(VERTEX));
	ALPHA_SCISSOR_THRESHOLD = mix(1.01, cut, near * smoothstep(0.08, 0.35, facing));
	NORMAL = normalize(v_n);   // (the same on both sides: not flipped for back faces)
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
	BACKLIGHT = c2 * 0.35;   // (light through the leaves, in the ramp's own colour)
}
