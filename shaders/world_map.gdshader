shader_type canvas_item;
// The full map (WorldMap): a sheet of old parchment with the island painted on it (map_paint.gdshaderinc),
// paper grain and fibres, tea stains, and burnt, torn, darkened edges (alpha falls to 0 past the char, so
// the 3D world shows round the ragged sheet). The paper stays put while the map pans and zooms under it.

#include "res://shaders/map_paint.gdshaderinc"

uniform vec2 sheet_px = vec2(800.0, 700.0);   // the sheet's size in screen pixels
uniform vec2 uv_origin = vec2(0.0);           // map uv at the sheet's top-left pixel
uniform vec2 uv_per_px = vec2(0.001);         // map uv per sheet pixel

void fragment() {
	vec2 sp = UV * sheet_px;
	vec2 muv = uv_origin + sp * uv_per_px;
	vec3 col = paint_map(muv, uv_per_px.x * map_size_m.x);
	// Paper: grain, fibres, a warm cast and a slight overall dimming (the world is gloomy; no glare)
	float grain = vn(sp * 0.7) * 0.5 + vn(sp * 1.9 + 5.0) * 0.5;
	float fibre = vn(sp * vec2(0.08, 1.3) + 2.0);
	col *= 0.93 + 0.07 * grain;
	col *= 0.97 + 0.05 * fibre;
	// Tea stains: blotches with a darker tide-mark ring
	float st = fbm(sp / 110.0 + 31.0);
	float ring = smoothstep(0.6, 0.625, st) - smoothstep(0.64, 0.7, st);
	col *= 1.0 - 0.07 * smoothstep(0.58, 0.75, st) - 0.1 * ring;
	float st2 = fbm(sp / 45.0 + 77.0);
	col *= 1.0 - 0.06 * (smoothstep(0.66, 0.69, st2) - smoothstep(0.7, 0.76, st2));
	// Burnt, torn edges: the distance to the sheet's edge, roughened at two scales
	vec2 e2 = min(sp, sheet_px - sp);
	float e = min(e2.x, e2.y);
	float nr = e + (fbm(sp / 38.0) - 0.5) * 34.0 + (vn(sp / 5.0) - 0.5) * 6.0;
	col *= 0.72 + 0.28 * smoothstep(0.0, 170.0, e);           // aged, darker toward the edges
	col = mix(col, vec3(0.42, 0.25, 0.11), (1.0 - smoothstep(14.0, 42.0, nr)) * 0.75);   // scorched
	col = mix(col, vec3(0.1, 0.055, 0.03), 1.0 - smoothstep(4.0, 12.0, nr));            // charred lip
	col *= 0.9;
	COLOR = vec4(col, smoothstep(1.0, 3.5, nr));
}
