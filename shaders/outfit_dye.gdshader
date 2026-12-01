shader_type spatial;
// A downloaded prebuilt outfit (Quaternius Ranger / Peasant) dyed for an NPC (OutfitDye): the atlas's texels
// belong to up to 8 material regions (art/tex/outfit_dye.py: soft weights in regions_a/b). Each region can be
//   dyed:     its colour replaced (the painted light and dark kept: texel light / the region's own mean light)
//   patterned: stripes, checks, plaid, a quilt or dots, laid out on the BODY (pos_map: each texel's rest-pose
//             point), so they run straight across UV seams and move with the cloth
// and the whole outfit can be worn (dirt, faded colour). The skin region (bare hands painted in the atlas)
// takes the hero's skin tone instead.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap;
uniform sampler2D regions_a : hint_default_black, filter_linear_mipmap;
uniform sampler2D regions_b : hint_default_black, filter_linear_mipmap;
uniform sampler2D pos_map : hint_default_black, filter_linear_mipmap;

// per region (sRGB): ref = the region's own mean colour; dye.rgb = its new colour, dye.a = how much
uniform vec3 ref[8];
uniform vec4 dye[8];
// pattern per region: x = kind (0 none, 1 stripes across, 2 stripes down, 3 checks, 4 plaid, 5 quilt, 6 dots),
// y = size (metres per repeat), z = how strong; pat_col = the pattern's colour (sRGB)
uniform vec3 pat[8];
uniform vec3 pat_col[8];
uniform int skin_region = -1;          // (a region that is bare skin: the hero's tone)
uniform vec3 skin_tone = vec3(0.66, 0.46, 0.32);
uniform float wear = 0.0;
uniform float dye_gain = 0.42;         // (dye colours are how the cloth should READ; the pack's albedos are dark)              // 0 new .. 1 old: faded, dirty toward the hems
uniform bool show_regions = false;     // (dev: each region in a false colour)

uniform float glow = 0.12;
uniform float rim_amount = 0.3;
uniform float rim_tint_amount = 0.5;

vec3 lin(vec3 c) { return pow(max(c, vec3(0.0)), vec3(2.2)); }
float lum(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// Patterns on the body's rest pose, as a 3D lattice (so they are even on the chest, a sleeve or a leg alike).
float band(vec3 f, float w) {      // (lines of a lattice: 1 on a line)
	vec3 d = abs(f - 0.5);
	return max(max(smoothstep(0.5 - w, 0.5 - w * 0.6, d.x), smoothstep(0.5 - w, 0.5 - w * 0.6, d.y)),
		smoothstep(0.5 - w, 0.5 - w * 0.6, d.z));
}

float pattern(vec3 p, vec3 pr) {
	int kind = int(pr.x + 0.5);
	float s = max(pr.y, 0.005);
	vec3 q = p / s;
	if (kind == 1) {          // stripes across
		return smoothstep(0.22, 0.27, abs(fract(q.y) - 0.5));
	} else if (kind == 2) {   // stripes down (lines across x and z: down every face)
		vec2 d = abs(fract(q.xz) - 0.5);
		return max(smoothstep(0.4, 0.44, d.x), smoothstep(0.4, 0.44, d.y));
	} else if (kind == 3) {   // checks
		vec3 c = floor(q);
		return mod(c.x + c.y + c.z, 2.0);
	} else if (kind == 4) {   // plaid: wide soft bands and thin sharp lines
		vec3 f = fract(q);
		float wide = band(f, 0.22) * 0.55;
		float thin = band(fract(q + 0.5), 0.04);
		return clamp(wide + thin, 0.0, 1.0);
	} else if (kind == 5) {   // quilt: stitched diamonds
		vec2 d = vec2(q.x + q.z + q.y, q.x + q.z - q.y);
		vec2 f = abs(fract(d) - 0.5);
		return 1.0 - smoothstep(0.03, 0.07, min(0.5 - f.x, 0.5 - f.y));
	} else if (kind == 6) {   // dots
		return 1.0 - smoothstep(0.17, 0.22, length(fract(q) - 0.5));
	}
	return 0.0;
}

void fragment() {
	vec3 tex = texture(albedo_tex, UV).rgb;            // (linear)
	vec4 wa = texture(regions_a, UV);
	vec4 wb = texture(regions_b, UV);
	float w[8] = float[8](wa.r, wa.g, wa.b, wa.a, wb.r, wb.g, wb.b, wb.a);
	vec3 p = texture(pos_map, UV).rgb;
	float total = 0.0;
	vec3 col = vec3(0.0);
	vec3 dbg = vec3(0.0);
	vec3 dpal[8] = vec3[8](vec3(0.9, 0.2, 0.2), vec3(0.2, 0.8, 0.2), vec3(0.2, 0.4, 0.95), vec3(0.95, 0.85, 0.2),
		vec3(0.8, 0.3, 0.9), vec3(0.2, 0.9, 0.9), vec3(1.0), vec3(0.1));
	for (int i = 0; i < 8; i++) {
		if (w[i] <= 0.001) {
			continue;
		}
		vec3 c = tex;
		vec3 rl = lin(ref[i]);
		// (the painted light and dark around the region's own mean, softened: a very dark cloth's highlights
		// would otherwise blow out once it is dyed light)
		float shade = clamp(pow(lum(tex) / max(lum(rl), 0.004), 0.7), 0.3, 1.7);
		if (i == skin_region) {
			c = mix(tex, lin(skin_tone) * shade, 1.0);
		} else {
			c = mix(tex, lin(dye[i].rgb) * dye_gain * shade, dye[i].a);
			if (pat[i].z > 0.0) {
				float m = pattern(p, pat[i]) * pat[i].z;
				c = mix(c, lin(pat_col[i]) * dye_gain * shade, m);
			}
		}
		col += c * w[i];
		dbg += dpal[i] * w[i];
		total += w[i];
	}
	col = total > 0.001 ? col / total : tex;
	if (wear > 0.0) {      // (faded toward grey, dirt rising from the hems)
		float g = lum(col);
		col = mix(col, vec3(g) * vec3(1.02, 0.98, 0.9), wear * 0.35);
		float dirt = smoothstep(0.75, 0.0, p.y) * wear;
		col = mix(col, col * vec3(0.55, 0.47, 0.38), dirt * 0.7);
	}
	if (show_regions) {
		col = lin(dbg / max(total, 0.001)) * (0.4 + 0.6 * lum(tex) / 0.2);
	}
	vec3 orm = texture(orm_tex, UV).rgb;
	ALBEDO = col;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.4;
	ROUGHNESS = orm.g;
	METALLIC = orm.b * 0.6;
	SPECULAR = 0.4;
	RIM = rim_amount;
	RIM_TINT = rim_tint_amount;
	EMISSION = col * glow;
}
