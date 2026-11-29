// Leaf-clump cards of the generated oaks (art/models/oak.py): alpha cutout, both sides drawn with the
// card's own normals (they point out from the crown's centre, so the canopy shades as one soft mass),
// light shining through from behind, a slow crown sway plus leaf flutter, a per-tree tint, and a bright top /
// dark underside to each crown.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float cut = 0.45;
uniform float wind = 1.0;
uniform vec3 back_light : source_color = vec3(0.16, 0.22, 0.07);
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
	v_tint = mix(vec3(0.9, 0.97, 0.86), vec3(1.06, 1.04, 0.86), hash(org.xz));
}

void fragment() {
	vec4 c = texture(leaves, UV);
	ALBEDO = c.rgb * v_tint * v_shade;
	ALPHA = c.a;
	// Cards dissolve when the camera is right inside them, or sees them edge-on (smeared leaves)
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	float facing = abs(dot(face, normalize(VERTEX)));
	float near = smoothstep(1.5, 5.0, length(VERTEX));
	ALPHA_SCISSOR_THRESHOLD = mix(1.01, cut, near * smoothstep(0.08, 0.35, facing));
	NORMAL = normalize(v_n);   // (the same on both sides: not flipped for back faces)
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
	BACKLIGHT = back_light;
}
