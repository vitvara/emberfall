shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled;
// A puff of the cloud wrapped round a high mountain (MountainClouds): a soft, ragged billboard, lit
// from above and grey underneath, drifting slowly. Fades out where it meets the slope (depth buffer:
// no hard line through the mountain) and when the camera comes close (no wall of white, little overdraw).
// Not fogged (the island's haze would tint them its own green-grey, darker than the mountain behind):
// instead they pale toward `far_tint` and thin a little with distance themselves.

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform vec3 lit : source_color = vec3(0.88, 0.89, 0.9);
uniform vec3 shade : source_color = vec3(0.58, 0.62, 0.67);
uniform float opacity = 0.8;
uniform float near_fade = 40.0;   // metres: gone this close to the camera
uniform vec3 far_tint : source_color = vec3(0.8, 0.82, 0.84);

varying float seed;

void vertex() {
	// Billboard: the instance's position and size, facing the camera (squashed: clouds are wide)
	float sc = length(MODEL_MATRIX[0].xyz);
	mat4 bb = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	bb = bb * mat4(vec4(sc, 0.0, 0.0, 0.0), vec4(0.0, sc * 0.55, 0.0, 0.0), vec4(0.0, 0.0, sc, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
	seed = fract(sin(dot(MODEL_MATRIX[3].xz, vec2(12.9898, 78.233))) * 43758.547);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;   // (UV.y runs down)
	vec2 nuv = UV * vec2(0.8, 0.45) + seed * 9.0 + vec2(TIME * 0.003, 0.0);
	float n = texture(noise_tex, nuv).r * 0.6 + texture(noise_tex, nuv * 2.6 + vec2(0.31 - TIME * 0.006, 0.17)).r * 0.4;
	float r = length(c * vec2(1.0, 1.15));
	float puff = smoothstep(1.0, 0.3, r + (0.55 - n) * 1.1);
	puff *= smoothstep(1.0, 0.55, c.y + (0.5 - n) * 0.4);   // (a flatter base)
	vec3 col = mix(shade, lit, smoothstep(0.5, -0.6, c.y + (0.5 - n) * 0.8));
	// Soft where it meets the mountain behind it, and gone up close
	float dz = texture(depth_tex, SCREEN_UV).r;
	vec4 sv = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, dz, 1.0);
	sv.xyz /= sv.w;
	float soft = smoothstep(0.0, 14.0, VERTEX.z - sv.z);
	float cam = smoothstep(near_fade, near_fade * 2.5, -VERTEX.z);
	float far = smoothstep(250.0, 1800.0, -VERTEX.z);
	ALBEDO = mix(col, far_tint, far * 0.6);
	ALPHA = clamp(puff * opacity * soft * cam * (1.0 - far * 0.35), 0.0, 1.0);
}
