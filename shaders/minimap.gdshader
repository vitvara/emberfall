shader_type canvas_item;
// The minimap: a round window onto the island map (WorldMap), centred on the hero, north up, painted as
// the parchment map (map_paint.gdshaderinc) with a soft darkening towards the rim.

#include "res://shaders/map_paint.gdshaderinc"

uniform vec2 centre = vec2(0.5);      // the hero, 0..1 across the map image
uniform vec2 span = vec2(0.1);        // the map distance (0..1 units) from the centre to the rim
uniform float px_m = 1.0;             // metres per screen pixel

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	vec2 uv = centre + d * span;
	vec3 c = paint_map(uv, px_m);
	c *= 0.94 + 0.06 * vn(UV * 300.0);
	c *= 0.88 * (1.0 - 0.3 * smoothstep(0.55, 1.0, r));
	COLOR = vec4(c, 1.0 - smoothstep(0.985, 1.0, r));
}
