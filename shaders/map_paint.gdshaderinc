// The island map's paint (WorldMap): turns the map image into an old hand-painted parchment map.
// Shared by world_map.gdshader (the full map sheet) and minimap.gdshader.
//   map_tex   RGB the painted land (biome-tinted ochre/olive, hill shading, roads, roofs); A the height
//             code: 0.5 at the waterline, 0 deep sea (past the image too), 1 high ground
//   wood_tex  one texel per WOOD metres: R woodland density, G conifers, B autumn/dead, A mystic
// The sea is painted here: grey-blue, darker along the coast, inked coastline (the 0.5 contour, a constant
// screen width at any zoom), ripple lines following the coast and small wave strokes in open water.
// Woods are a soft green wash with little inked tree glyphs (lobed crowns or pines, never plain discs) on
// a grid whose cell size follows the zoom so the glyphs stay about the same size on screen.

uniform sampler2D map_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D wood_tex : filter_linear, repeat_disable;
uniform vec2 map_size_m = vec2(1000.0);   // metres the map image covers

const vec3 INK = vec3(0.21, 0.13, 0.07);
const vec3 SEA_FAR = vec3(0.56, 0.61, 0.58);
const vec3 SEA_COAST = vec3(0.33, 0.42, 0.45);
const vec3 BEACH = vec3(0.86, 0.78, 0.58);

float h21(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += a * vn(p);
		p = p * 2.03 + vec2(17.1, 9.3);
		a *= 0.5;
	}
	return s / 0.9375;
}

// iq's isosceles triangle: apex at the origin, base at y = q.y (y down), half-width q.x
float sd_tri(vec2 p, vec2 q) {
	p.x = abs(p.x);
	vec2 a = p - q * clamp(dot(p, q) / dot(q, q), 0.0, 1.0);
	vec2 b = p - q * vec2(clamp(p.x / q.x, 0.0, 1.0), 1.0);
	float s = -sign(q.y);
	vec2 d = min(vec2(dot(a, a), s * (p.x * q.y - p.y * q.x)), vec2(dot(b, b), s * (p.y - q.y)));
	return -sqrt(d.x) * sign(d.y);
}

// One inked tree in its cell (q: -0.5..0.5, y down; pxu: one screen pixel in cell units).
// Returns premultiplied-ish (rgb, alpha).
vec4 tree_glyph(vec2 q, float pine, vec3 green, float pxu) {
	vec4 o = vec4(0.0);
	// ground shadow to the south-east
	vec2 sq = (q - vec2(0.07, 0.31)) / vec2(0.28, 0.08);
	float sh = (1.0 - smoothstep(0.6, 1.0, length(sq))) * 0.3;
	o = vec4(INK * 0.6, sh);
	float d;
	if (pine > 0.5) {
		float t1 = sd_tri(q - vec2(0.0, -0.42), vec2(0.17, 0.3));
		float t2 = sd_tri(q - vec2(0.0, -0.25), vec2(0.24, 0.36));
		d = min(t1, t2);
	} else {
		float c1 = length(q - vec2(-0.15, -0.02)) - 0.18;
		float c2 = length(q - vec2(0.15, -0.02)) - 0.18;
		float c3 = length(q - vec2(0.0, -0.17)) - 0.21;
		d = min(min(c1, c2), c3);
	}
	// trunk
	vec2 tb = abs(q - vec2(0.0, 0.2)) - vec2(0.035, 0.12);
	float trunk = 1.0 - smoothstep(-pxu * 0.5, pxu * 0.5, max(tb.x, tb.y));
	o = mix(o, vec4(INK, 1.0), trunk);
	float fill = 1.0 - smoothstep(-pxu * 0.5, pxu * 0.5, d);
	vec3 lit = green * (1.12 - 0.5 * (q.x + 0.25) - 0.25 * (q.y + 0.2));   // lit from the north-west
	o = mix(o, vec4(lit, 1.0), fill);
	float line = 1.0 - smoothstep(pxu * 0.25, pxu * 0.95, abs(d));
	o = mix(o, vec4(INK, 1.0), line * 0.8);
	return o;
}

// The painted map at uv (0..1 across the image), px_m metres per screen pixel. Returns rgb.
vec3 paint_map(vec2 uv, float px_m) {
	vec2 P = uv * map_size_m;   // metres
	bool inside = uv.x >= 0.0 && uv.y >= 0.0 && uv.x <= 1.0 && uv.y <= 1.0;
	vec4 m = inside ? texture(map_tex, uv) : vec4(BEACH, 0.0);
	float a = m.a;
	vec2 em = min(uv, 1.0 - uv) * map_size_m;   // (the sea fades to open water at the image's edge)
	if (a < 0.5) a *= smoothstep(0.0, 50.0, min(em.x, em.y));
	float fw = max(fwidth(a), 1e-4);
	float land = smoothstep(0.5 - fw * 0.5, 0.5 + fw * 0.5, a);
	// Land: the painted colour, a watercolour mottle and a dry-brush grain
	vec3 lc = m.rgb;
	float mott = fbm(P / 70.0);
	lc *= 0.9 + 0.18 * mott;
	lc *= 0.96 + 0.08 * vn(P * vec2(0.05, 0.22) + vec2(3.0, 7.0));
	lc = mix(lc, BEACH, (1.0 - smoothstep(0.5, 0.53, a)) * 0.55);   // a pale rim of beach
	// Woods: a soft green wash, then glyphs
	vec4 w = inside ? texture(wood_tex, uv) : vec4(0.0);
	vec3 green = mix(vec3(0.40, 0.46, 0.24), vec3(0.6, 0.42, 0.2), w.b);
	green = mix(green, vec3(0.3, 0.44, 0.38), w.a);
	green = mix(green, vec3(0.27, 0.37, 0.23), w.g * 0.6);
	lc = mix(lc, green * 1.12, smoothstep(0.05, 0.6, w.r) * 0.5 * land);
	float cs = exp2(round(log2(max(13.0 * px_m, 3.0))));   // glyph cell (metres), steps with the zoom
	vec2 base = floor(P / cs);
	for (int gy = -1; gy <= 1; gy++) {   // (neighbours too: jittered glyphs overlap, lower rows in front)
		for (int gx = -1; gx <= 1; gx++) {
			vec2 cell = base + vec2(float(gx), float(gy));
			vec2 jit = (vec2(h21(cell + 3.1), h21(cell + 7.7)) - 0.5) * 0.55;
			vec2 cc = (cell + 0.5 + jit) * cs;
			vec2 q = (P - cc) / cs;
			if (abs(q.x) > 0.5 || q.y < -0.75 || q.y > 0.45) {
				continue;
			}
			vec2 cuv = cc / map_size_m;
			vec4 wc = texture(wood_tex, cuv);
			float pick = h21(cell * 1.37 + 11.0);
			if (!inside || pick >= smoothstep(0.18, 0.85, wc.r) * 0.8 || textureLod(map_tex, cuv, 0.0).a < 0.52) {
				continue;
			}
			vec3 g = mix(vec3(0.44, 0.5, 0.27), vec3(0.66, 0.46, 0.22), step(0.5, wc.b + (h21(cell + 5.0) - 0.5) * 0.6));
			g = mix(g, vec3(0.34, 0.49, 0.43), step(0.5, wc.a + (h21(cell + 9.0) - 0.5) * 0.6));
			float pine = step(1.0 - wc.g, h21(cell + 2.0));
			vec4 tg = tree_glyph(q, pine, g * (0.95 + 0.18 * h21(cell + 4.0)), px_m / cs);
			lc = mix(lc, tg.rgb, tg.a);
		}
	}
	// Sea: darker along the coast, ripple lines following it, small wave strokes further out
	vec3 sc = mix(SEA_FAR, SEA_COAST, smoothstep(0.12, 0.5, a));
	sc *= 0.94 + 0.1 * fbm(P / 90.0 + 4.0);
	float s = (0.5 - a) / 0.04;
	float fs = max(fwidth(s), 1e-4);
	float rip = 1.0 - smoothstep(0.35, 1.0, abs(fract(s + 0.5) - 0.5) / fs);
	sc = mix(sc, INK * 1.3, rip * step(0.5, s) * (1.0 - smoothstep(0.5, 3.6, s)) * 0.5);
	float wcs = exp2(round(log2(max(34.0 * px_m, 6.0))));
	vec2 wcell = floor(P / wcs);
	vec2 wq = (P - (wcell + 0.5) * wcs) / wcs - (vec2(h21(wcell + 1.3), h21(wcell + 8.1)) - 0.5) * 0.5;
	float wy = wq.y + 0.06 * sin(wq.x * 18.0);
	float stroke = (1.0 - smoothstep(0.012, 0.012 + px_m / wcs * 1.1, abs(wy))) * (1.0 - smoothstep(0.16, 0.22, abs(wq.x)));
	sc = mix(sc, INK * 1.4, stroke * step(h21(wcell + 0.7), 0.45) * (1.0 - smoothstep(0.2, 0.34, a)) * 0.45);
	vec3 col = mix(sc, lc, land);
	// The coastline (and river banks) in ink
	float d = abs(a - 0.5) / fw;
	col = mix(col, INK, (1.0 - smoothstep(0.55, 1.35, d)) * 0.9);
	return col;
}
