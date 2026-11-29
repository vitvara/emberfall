shader_type sky;
// A painted-looking sky: a soft colour gradient, flat-bottomed clouds with crisp painted edges and a
// lighter sunny side, and a glowing sun. The open world blends the colours from the Outpost's ash night
// to the farmland's clear day.

uniform vec3 top_color : source_color = vec3(0.24, 0.47, 0.86);
uniform vec3 horizon_color : source_color = vec3(0.78, 0.87, 0.95);
uniform vec3 ground_color : source_color = vec3(0.36, 0.42, 0.3);
uniform vec3 cloud_color : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 cloud_shade : source_color = vec3(0.66, 0.72, 0.84);
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.45;
uniform float horizon_glow : hint_range(0.0, 2.0) = 0.6;
uniform float sun_glow : hint_range(0.0, 2.0) = 0.5;
uniform float sun_strength : hint_range(0.0, 2.0) = 1.0;   // scales the disc and its halo (HubWorld.GLARE)
uniform sampler2D cloud_noise : repeat_enable, filter_linear_mipmap;

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 col;
	if (h >= 0.0) {
		col = mix(horizon_color, top_color, pow(clamp(h, 0.0, 1.0), 0.5));
	} else {
		col = mix(horizon_color, ground_color, smoothstep(0.0, 0.12, -h));
	}
	float sd = LIGHT0_ENABLED ? max(dot(d, LIGHT0_DIRECTION), 0.0) : 0.0;
	// Clouds: a layer overhead, squashed toward the horizon
	if (h > 0.0) {
		vec2 uv = d.xz / (h + 0.12) * 0.22;
		float n = texture(cloud_noise, uv).r * 0.65 + texture(cloud_noise, uv * 2.7 + 0.31).r * 0.35;
		float edge = 1.0 - cloud_cover;
		float m = smoothstep(edge, edge + 0.05, n);              // crisp outline
		float body = smoothstep(edge, edge + 0.28, n);           // lighter towards the middle
		vec3 cc = mix(cloud_shade, cloud_color, body);
		cc += LIGHT0_COLOR * pow(sd, 6.0) * 0.25 * (1.0 - body);  // sun-lit rims
		m *= smoothstep(0.0, 0.18, h);                           // fade out into the haze
		col = mix(col, cc, m * 0.92);
	}
	// A warm haze along the horizon and around the sun
	col += horizon_color * horizon_glow * 0.25 * (1.0 - smoothstep(0.0, 0.25, abs(h)));
	if (LIGHT0_ENABLED) {
		float disc = smoothstep(cos(LIGHT0_SIZE * 1.6), cos(LIGHT0_SIZE * 1.2), sd);
		col += LIGHT0_COLOR * sun_strength * (disc * 6.0 + pow(sd, 40.0) * sun_glow + pow(sd, 6.0) * sun_glow * 0.15);
	}
	COLOR = col;
}
