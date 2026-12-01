shader_type spatial;
render_mode cull_disabled, depth_draw_never, specular_schlick_ggx;
// The prologue's rivers (PrologueWorld): a ribbon along each river, painted like the sea. Clear over the
// shallow gravel beds, deepening in the deep one; soft ripples that flow downstream, faster mid-stream; a
// ragged foam line where it laps the banks; a bow wave and wake where heroes wade (water_ripples.gdshaderinc).
//   UV.x = 0..1 across the ribbon, UV.y = metres downstream, UV2 = the downstream direction (world x, z),
//   COLOR.a = opacity (a branch fades in across its parent's edge where it leaves or rejoins it)
//
// Flow is "two-phase" texture distortion (Catlike Coding's Flow tutorial; the Waterways add-on's river
// shader): two copies of the ripples slide downstream half a cycle apart, each fading out as it resets,
// so the texture never stretches however long it runs (one ever-sliding copy, faster mid-stream than at
// the banks, shears into long streaks). A low-frequency noise staggers the cycle so it doesn't pulse.
// Normals come from a real normal texture; the fine octave is only drawn near the camera.

#include "res://shaders/water_ripples.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 shallow : source_color = vec3(0.42, 0.78, 0.72);
uniform vec3 deep : source_color = vec3(0.08, 0.32, 0.42);
uniform vec3 foam_color : source_color = vec3(0.95, 0.98, 0.95);
uniform float speed = 1.4;        // metres per second mid-stream
uniform float width = 8.0;        // ribbon width (m): UV.x in metres
uniform float cycle = 1.6;        // seconds per flow phase
uniform float bump = 0.55;        // ripple strength
uniform float detail_end = 45.0;  // metres: the fine ripple octave fades out by here
uniform float foam_depth = 1.0;   // scales the bank foam band: < 1 for brooks (shallow all over, else all foam)

varying vec3 wpos;
varying vec2 fdir;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	fdir = UV2;
}

// One flow phase: the distorted UV (xy) and its weight (z), a triangle wave that is 0 at the reset.
vec3 flow_uvw(vec2 uv, vec2 flow, float t, float phase, vec2 jump) {
	float p = fract(t + phase);
	vec3 o;
	o.xy = uv - flow * (p - 0.5) + phase + (t - p) * jump;
	o.z = 1.0 - abs(1.0 - 2.0 * p);
	return o;
}

void fragment() {
	// Water depth over the bed behind this pixel
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	v.xyz /= v.w;
	vec3 bed = (INV_VIEW_MATRIX * vec4(v.xyz, 1.0)).xyz;
	float down = max(wpos.y - bed.y, 0.0);

	float mid = 1.0 - abs(UV.x * 2.0 - 1.0);              // 0 at the banks, 1 mid-stream
	float spd = speed * (0.45 + 0.55 * mid);
	vec2 uv = vec2(UV.x * width, UV.y);                     // metres: across, downstream
	vec2 flow = vec2(0.0, spd * cycle);                     // metres slid per cycle
	float stagger = texture(noise_tex, wpos.xz * 0.013).r * 2.0;
	float t = TIME / cycle + stagger;
	vec3 a = flow_uvw(uv, flow, t, 0.0, vec2(0.24, 0.2083));
	vec3 b = flow_uvw(uv, flow, t, 0.5, vec2(0.24, 0.2083));

	// Ripple normals (tangent space of the ribbon: x across, y downstream)
	vec2 sa = vec2(0.13, 0.09);                             // stretched a little along the current
	vec3 na = texture(normal_tex, a.xy * sa).rgb * 2.0 - 1.0;
	vec3 nb = texture(normal_tex, b.xy * sa).rgb * 2.0 - 1.0;
	vec2 slope = na.xy * a.z + nb.xy * b.z;
	float near = 1.0 - smoothstep(detail_end * 0.6, detail_end, -VERTEX.z);
	if (near > 0.0) {
		vec3 fa = texture(normal_tex, a.xy * sa * 2.7 + 0.37).rgb * 2.0 - 1.0;
		vec3 fb = texture(normal_tex, b.xy * sa * 2.7 + 0.37).rgb * 2.0 - 1.0;
		slope = slope * (1.0 - 0.35 * near) + (fa.xy * a.z + fb.xy * b.z) * 0.35 * near;
	}
	slope *= bump * (0.6 + 0.4 * spd / max(speed, 0.01));
	// Colour and foam texture ride the same two phases (no shear)
	float ca = texture(noise_tex, a.xy * vec2(0.21, 0.12)).r;
	float cb = texture(noise_tex, b.xy * vec2(0.21, 0.12)).r;
	float cn = ca * a.z + cb * b.z;

	// Downstream direction in the world → world-space normal
	vec2 fd = normalize(fdir + vec2(0.0, 1e-5));
	vec2 ax = vec2(fd.y, -fd.x);                            // UV.x's direction across the ribbon
	vec2 ws = ax * slope.x + fd * slope.y;
	vec4 rip = hero_ripples(wpos, cn, TIME);
	ws += rip.xy;
	vec3 n_world = normalize(vec3(-ws.x, 1.0, -ws.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	vec3 col = mix(shallow, deep, smoothstep(0.15, 2.2, down));
	col *= 0.94 + 0.12 * cn;
	col *= 1.0 + clamp(rip.w, -0.6, 0.8) * 0.28;   // (the heroes' wake: lighter crests, darker troughs)
	// Foam: a soft ragged line along the banks, a few flecks where it runs fast, the heroes' wakes
	float edge = (1.0 - smoothstep(0.0, (0.08 + 0.12 * cn) * foam_depth, down)) * (0.65 + 0.35 * cn);
	float fleck = smoothstep(0.72, 0.86, cn) * mid * 0.25 * spd / max(speed, 0.01);
	float foam = clamp(edge + fleck + rip.z, 0.0, 1.0);
	ALBEDO = mix(col, foam_color, foam);
	ALPHA = clamp(mix(0.5, 0.94, smoothstep(0.0, 2.0, down)) + foam, 0.0, 1.0)
		* smoothstep(0.0, 0.06, min(UV.x, 1.0 - UV.x) * 2.0 + 0.02) * COLOR.a;
	ROUGHNESS = mix(0.14, 0.6, foam);
	SPECULAR = 0.4;
}
