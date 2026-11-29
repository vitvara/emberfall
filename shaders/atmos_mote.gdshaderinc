// Drifting atmosphere particles (Atmosphere): falling leaves, dandelion fluff, ash flakes, and (additive)
// embers and fireflies. Billboards that pick a cell of a 2x2 atlas per particle and "tumble": the card
// narrows and widens and shows its darker back, so a leaf reads as flipping over as it falls rather than
// as a flat sticker. Shared by atmos_mote.gdshader (blended) and atmos_glow.gdshader (additive).

uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform int cell = -1;               // -1: a random cell per particle
uniform float tumble = 1.0;          // 0: no flipping (fluff), 1: leaves
uniform float near_fade = 1.2;       // metres: fades out right in front of the camera
uniform vec3 tint : source_color = vec3(1.0);

varying float v_flip;
varying vec2 v_cell;

float h1(float n) { return fract(sin(n * 12.9898) * 43758.5453); }

void vertex() {
	float id = float(INSTANCE_ID);
	float ph = h1(id) * 6.283;
	float sp = mix(1.4, 3.2, h1(id + 7.1));
	v_flip = cos(TIME * sp * tumble + ph);
	VERTEX.x *= mix(1.0, max(abs(v_flip), 0.12), tumble);
	int c = cell >= 0 ? cell : int(h1(id + 3.3) * 4.0) % 4;
	v_cell = vec2(float(c % 2), float(c / 2)) * 0.5;
	// Particle billboard (as StandardMaterial3D's BILLBOARD_PARTICLES), keeping the particle's spin
	mat4 w = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	float a = INSTANCE_CUSTOM.x;
	w = w * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * w;
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec4 t = texture(atlas, v_cell + UV * 0.5);
	vec3 c = t.rgb * COLOR.rgb * tint;
	c *= mix(1.0, mix(0.62, 1.0, step(0.0, v_flip)), tumble);   // the back of the leaf is in shade
	float fade = smoothstep(near_fade * 0.5, near_fade * 1.5, -VERTEX.z);
	ALBEDO = c;
	ALPHA = t.a * COLOR.a * fade;
}
