shader_type canvas_item;
// The minimap: a round window onto the island map (WorldMap), centred on the hero, north up, with a
// soft dark vignette towards the rim.

uniform vec2 centre = vec2(0.5);      // the hero, 0..1 across the map image
uniform vec2 span = vec2(0.1);        // the map distance (0..1 units) from the centre to the rim

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	vec2 uv = centre + d * span;
	vec4 c = texture(TEXTURE, uv);
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		c = vec4(0.11, 0.32, 0.5, 1.0);   // (open sea past the map's edge)
	}
	c.rgb *= 1.0 - 0.35 * smoothstep(0.6, 1.0, r);
	c.a = 1.0 - smoothstep(0.985, 1.0, r);
	COLOR = c;
}
