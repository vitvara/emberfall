// Heroes in the water (WaterFx, scripts/world/water_fx.gd): a wake laid along the path each hero has
// actually walked, a small bow wave at their legs, a slow swell round them standing still, and a little
// soft foam at the legs. Mostly the surface's slope changes (the light on it), no rings of white.
//
// The wake is a trail in the world, not a shape stuck to the hero: WaterFx records points along each
// hero's path (with when they were made), and for each pixel the shader finds the nearest point of that
// path and how long ago the hero passed it. Two soft swells spread outward from the path as it ages and
// fade away, so the wake grows in behind the hero (it doesn't appear all at once), bends where they
// turned, and stays where it was laid (turning round doesn't swing it).
// Computed per pixel from a few dozen points (no render target, no extra pass); the shader skips it
// outside a box round the trails, and entirely while nobody is in the water.
//   waders[i]      xyz = the surface at a hero's legs, w = strength 0..1 (0: not in the water)
//   wader_vel[i]   xy = heading (world x, z, unit), z = speed (m/s, smoothed)
//   trail[i]       x, y = a path point (world x, z), z = when the hero passed it (ripple_clock), w = which
//                  hero (whole part: consecutive points of one hero join) + speed / 10 (fraction)

const int RIPPLE_WADERS = 4;
const int RIPPLE_TRAIL = 48;
const float WAKE_LIFE = 2.4;     // seconds a stretch of wake lasts (WaterFx.LIFE)
const float WAKE_SPREAD = 1.3;   // metres per second each swell moves out from the path

uniform bool ripples_on = false;
uniform float ripple_clock = 0.0;
uniform vec4 waders[4];
uniform vec4 wader_vel[4];
uniform vec4 trail[48];
uniform int trail_n = 0;
uniform vec4 ripple_box = vec4(0.0);   // world x0, z0, x1, z1 round the trails: nothing to do outside

// At the hero's legs: the bow wave pushed ahead (small: it may turn with them) and, standing still, a slow
// low swell breathing out
float legs_h(vec2 p, vec4 w, vec4 v, float t) {
	vec2 rel = p - w.xz;
	float ahead = dot(rel, v.xy) - 0.4;
	float across = dot(rel, vec2(-v.y, v.x));
	float mv = clamp(v.z / 3.0, 0.0, 1.0);
	float h = exp(-ahead * ahead * 4.0 - across * across * 2.5) * 0.5 * mv;
	float ph = fract(t * 0.45);
	float sw = length(rel) - 0.5 - ph * 2.4;
	h += exp(-sw * sw * 3.0) * (1.0 - ph) * 0.35 * (1.0 - mv);
	return h * w.w;
}

// x, y: the surface slope along world x and z; z: foam (0..1); w: the wave's height (crests +, troughs -:
// shade with it). n: any noise 0..1 (ragged foam).
vec4 hero_ripples(vec3 wp, float n, float t) {
	vec4 o = vec4(0.0);
	if (!ripples_on || wp.x < ripple_box.x || wp.z < ripple_box.y || wp.x > ripple_box.z || wp.z > ripple_box.w) {
		return o;
	}
	vec2 p = wp.xz;
	// The wake: the nearest point of any hero's trail, and how long ago they passed it
	float bd = 1e9;
	float age = 0.0;
	float spd = 0.0;
	vec2 away = vec2(0.0);
	for (int i = 0; i < RIPPLE_TRAIL - 1; i++) {
		if (i + 1 >= trail_n) {
			break;
		}
		vec4 a = trail[i];
		vec4 b = trail[i + 1];
		if (floor(a.w) != floor(b.w)) {
			continue;
		}
		vec2 ab = b.xy - a.xy;
		float l2 = dot(ab, ab);
		float f = l2 > 1e-6 ? clamp(dot(p - a.xy, ab) / l2, 0.0, 1.0) : 0.0;
		vec2 rel = p - (a.xy + ab * f);
		float d2 = dot(rel, rel);
		if (d2 < bd) {
			bd = d2;
			age = ripple_clock - mix(a.z, b.z, f);
			spd = mix(fract(a.w), fract(b.w), f) * 10.0;
			away = rel;
		}
	}
	if (bd < 64.0) {
		float d = sqrt(bd);
		age = max(age, 0.0);
		float s = 0.25 + age * WAKE_SPREAD;   // where the swell has spread to
		float wd = 0.3 + age * 0.3;           // and how wide it has grown
		float fade = smoothstep(0.0, 0.4, age) * (1.0 - smoothstep(WAKE_LIFE * 0.35, WAKE_LIFE, age))
			* clamp(spd / 3.0, 0.0, 1.0);
		float x = (d - s) / wd;
		float g = exp(-x * x);                       // the swell either side
		float tr = exp(-d * d / (wd * wd * 2.0));    // a shallow trough down the path
		float h = (g * 0.8 - tr * 0.3) * fade;
		float dh = (g * 0.8 * (-2.0 * x / wd) + tr * 0.3 * d / (wd * wd)) * fade;
		o.xy += (d > 1e-4 ? away / d : vec2(0.0)) * dh * 0.3;
		o.w += h;
		o.z += smoothstep(0.5, 0.8, h) * smoothstep(0.3, 0.7, n) * 0.3;
	}
	// At each hero's legs: the bow wave, the swell standing still, a broken collar of foam
	for (int i = 0; i < RIPPLE_WADERS; i++) {
		vec4 w = waders[i];
		if (w.w <= 0.0 || abs(wp.y - w.y) > 0.5) {
			continue;
		}
		vec4 v = wader_vel[i];
		const float e = 0.12;
		float h0 = legs_h(p, w, v, t);
		float hx = legs_h(p + vec2(e, 0.0), w, v, t);
		float hz = legs_h(p + vec2(0.0, e), w, v, t);
		o.xy += vec2(hx - h0, hz - h0) / e * 0.3;
		o.w += h0;
		float r = length(p - w.xz) + (n - 0.5) * 0.35;
		o.z += smoothstep(0.75, 0.3, r) * 0.55 * w.w;
	}
	o.z = clamp(o.z, 0.0, 1.0);
	return o;
}
