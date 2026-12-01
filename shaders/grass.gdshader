shader_type spatial;
// Ground cover cards (scripts/world/ground_cover.gd): alpha-cutout painted tufts from an atlas of four
// cells, swaying in gusts of wind, bending away from the hero, lit like the ground they grow from and
// shrinking away into the distance (no popping at the edge of the scatter).
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 atlas_px = vec2(2048.0, 512.0);   // (the whole atlas, for mip scaling)
uniform float cells = 4.0;
uniform float rows = 1.0;                    // the biome atlas: one row of cells per biome (INSTANCE_CUSTOM.b)
uniform vec2 fade = vec2(26.0, 38.0);        // start and end of the shrink (m from the camera)
uniform float wind = 0.16;                   // sway at the tips (m)
uniform float wind_speed = 1.3;
uniform vec4 push = vec4(0.0, -100.0, 0.0, 1.3);   // xyz: the hero's feet (world), w: radius
uniform vec3 dry : source_color = vec3(0.62, 0.6, 0.24);
uniform vec3 lush : source_color = vec3(0.2, 0.4, 0.18);
uniform float brightness = 1.0;
uniform vec3 ground : source_color = vec3(0.2, 0.42, 0.13);   // the terrain grass's average colour
uniform vec3 grounds[5];                     // ...per biome row (when rows > 1)
uniform float tint_var = 1.0;                // 1: dry/lush tints per tuft; 0: brightness only (the palette biomes)
uniform float glow = 0.0;                    // emission on cells marked glowing (INSTANCE_CUSTOM.a)

varying float v_tip;      // 0 at the root, 1 at the top
varying float v_var;      // per tuft: -1 lush .. 1 dry
varying float v_cell;
varying float v_row;
varying float v_glow;

void vertex() {
	vec3 org = MODEL_MATRIX[3].xyz;
	float s = 1.0 - smoothstep(fade.x, fade.y, distance(org, CAMERA_POSITION_WORLD));
	v_tip = 1.0 - UV.y;
	v_var = INSTANCE_CUSTOM.g * 2.0 - 1.0;
	v_cell = INSTANCE_CUSTOM.r;
	v_row = INSTANCE_CUSTOM.b;
	v_glow = INSTANCE_CUSTOM.a;
	VERTEX *= s;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Wind: slow gusts rolling across the meadow plus a quicker flutter
	float gust = sin(TIME * wind_speed * 0.45 + wp.x * 0.06 + wp.z * 0.045) * 0.5 + 0.5;
	float ph = TIME * wind_speed + wp.x * 0.35 + wp.z * 0.27;
	vec3 off = vec3(sin(ph) * 0.6 + 0.7, 0.0, sin(ph * 0.8 + 1.7) * 0.4 + 0.3) * wind * (0.35 + 0.9 * gust);
	// Bend away from the hero
	vec3 away = wp - push.xyz;
	away.y = 0.0;
	float pd = length(away);
	float pk = (1.0 - smoothstep(push.w * 0.3, push.w, pd)) * step(abs(wp.y - push.y), 2.5);
	off += (pd > 0.001 ? away / pd : vec3(0.0)) * pk * 0.55;
	off *= v_tip * v_tip;
	off.y -= length(off.xz) * 0.35 * v_tip;   // (bent blades get shorter)
	VERTEX += inverse(mat3(MODEL_MATRIX)) * off;
}

void fragment() {
	vec2 uv = vec2((UV.x + v_cell) / cells, (UV.y + v_row) / rows);
	vec4 c = texture(atlas, uv);
	// Mip levels average thin blades away: scale alpha up as the card shrinks on screen
	vec2 px = uv * atlas_px;
	float lod = log2(max(max(length(dFdx(px)), length(dFdy(px))), 1.0));
	ALPHA = clamp(c.a * (1.0 + lod * 0.35), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	vec3 col = c.rgb;
	// Per tuft: a little drier or lusher, never on the flowers' petals (orange/yellow, red > green)
	float leafy = step(col.r, col.g * 0.95);
	col = mix(col, col * (v_var > 0.0 ? dry : lush) * 2.2, abs(v_var) * 0.35 * leafy * tint_var);
	col *= 1.0 + v_var * 0.12 * (1.0 - tint_var);
	// The root melts into the ground's colour (no hard line where the card meets the terrain)
	vec3 g = rows > 1.0 ? grounds[clamp(int(v_row + 0.5), 0, 4)] : ground;
	col = mix(g * mix(0.75, 1.0, c.r), col, smoothstep(0.02, 0.35, v_tip));
	ALBEDO = col * brightness;
	// Lit like the ground under it, so tufts melt into the terrain instead of reading as cards
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.95;
	// Glowing blooms and caps (the mystic biome): their bright parts light up
	float lum = dot(c.rgb, vec3(0.3, 0.55, 0.15));
	EMISSION = c.rgb * glow * v_glow * smoothstep(0.45, 0.8, lum);
	BACKLIGHT = vec3(0.35, 0.42, 0.15) * v_tip;
	AO = mix(0.55, 1.0, v_tip);
	AO_LIGHT_AFFECT = 0.4;
}
