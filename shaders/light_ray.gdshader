shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Sunbeams pouring down through a gap in the canopy (Atmosphere.build_rays). One mesh per gap holds a fan
// of shafts spreading from the gap plus a soft glow in the leaves where the light comes in.
// Each shaft is one strip that turns round its own axis to face the camera, so it reads as a round shaft of
// light from every side (never a flat card). It is brightest up in the canopy and thins out on the way down,
// dust drifts through it, it melts softly into the ground and trunks (depth fade), and it fades when seen
// end-on, very close or far away. The pool of light on the ground is a SpotLight3D per gap.
//   vertex   = a point on the shaft's centre line (glow: its centre); NORMAL = the shaft's direction
//   UV       = x across 0..1, y along 0 (canopy) .. 1 (ground)
//   CUSTOM0  = half width, brightness, seed, kind (0 shaft, 1 glow)

uniform sampler2D ray_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 color : source_color = vec3(1.0, 0.92, 0.7);
uniform float strength = 0.0;        // set by Atmosphere from the woods/jungle mood and daylight
uniform float far = 75.0;

varying vec4 v_c;
varying float v_end_on;
varying vec3 v_world;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x),
				mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x),
				mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	v_c = CUSTOM0;
	mat4 inv = inverse(MODEL_MATRIX);
	vec3 cam = (inv * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec3 to_cam = normalize(cam - VERTEX);
	if (CUSTOM0.w < 0.5) {
		vec3 dir = normalize(NORMAL);
		vec3 side = cross(dir, to_cam);
		float sl = length(side);
		side = sl > 1e-4 ? side / sl : vec3(1.0, 0.0, 0.0);
		VERTEX += side * CUSTOM0.x * (UV.x * 2.0 - 1.0);
		v_end_on = abs(dot(dir, to_cam));
	} else {
		vec3 r = normalize((inv * vec4(INV_VIEW_MATRIX[0].xyz, 0.0)).xyz);
		vec3 u = normalize((inv * vec4(INV_VIEW_MATRIX[1].xyz, 0.0)).xyz);
		VERTEX += (r * (UV.x * 2.0 - 1.0) + u * (1.0 - UV.y * 2.0)) * CUSTOM0.x;
		VERTEX += to_cam * CUSTOM0.x * 0.5;   // (a little toward the camera so the leaves do not slice it)
		v_end_on = 0.0;
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float dist = length(VERTEX);
	float fade = smoothstep(0.8, 5.0, dist) * (1.0 - smoothstep(far * 0.6, far, dist));
	// Melt into whatever is behind (ground, trunks, the hero) instead of a hard line where it cuts through
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float scene = -vp.z / vp.w;
	float a;
	if (v_c.w < 0.5) {
		fade *= clamp((scene + VERTEX.z) / 2.5, 0.0, 1.0);
		float x = UV.x;
		float t = UV.y;
		float streak = texture(ray_tex, vec2(x, t * 0.35 + v_c.z - TIME * 0.006)).a;
		float edge = smoothstep(0.0, 0.35, x) * smoothstep(1.0, 0.65, x);
		// in from the leaves at the top, strongest just under the canopy, thinning toward the ground
		float along = smoothstep(0.0, 0.1, t) * mix(1.0, 0.3, smoothstep(0.08, 1.0, t));
		// dust and haze drifting through the light
		vec3 q = v_world * vec3(0.55, 0.3, 0.55) + vec3(TIME * 0.05, -TIME * 0.12, TIME * 0.03);
		float dust = vnoise(q) * 0.65 + vnoise(q * 2.7) * 0.35;
		float specks = smoothstep(0.86, 0.97, vnoise(v_world * 5.0 + vec3(0.0, -TIME * 0.25, TIME * 0.1)));
		float shimmer = 0.75 + 0.25 * sin(TIME * 0.8 + v_c.z * 6.0) * sin(TIME * 0.31 + v_c.z * 11.0);
		a = streak * edge * along * (0.55 + 0.7 * dust) * shimmer + specks * edge * along * 0.6;
		a *= 1.0 - smoothstep(0.55, 0.95, v_end_on);
	} else {
		fade *= clamp((scene + VERTEX.z) / 1.5, 0.0, 1.0);
		vec2 p = UV * 2.0 - 1.0;
		float r2 = dot(p, p);
		a = exp(-r2 * 5.0) * 0.9 + exp(-r2 * 22.0) * 0.8;
		a *= 0.85 + 0.15 * sin(TIME * 0.7 + v_c.z * 9.0);
	}
	ALBEDO = color * a * fade * strength * v_c.y;
}
