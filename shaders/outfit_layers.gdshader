shader_type spatial;
// A hero's body wearing painted outfit pieces (art/models/armor_kit.py, cloth_paint.py): the body's own
// skin, then the Legs item where its mask's green is, then the Chest item where its mask's red is.
// Every texture is on the body's own UVs, so pieces from different outfits layer freely.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D skin_albedo : source_color, filter_linear_mipmap;
uniform sampler2D skin_normal : hint_normal, filter_linear_mipmap;
uniform sampler2D skin_rough : hint_default_white, filter_linear_mipmap;
uniform bool has_skin_normal = false;

uniform bool chest_on = false;
uniform sampler2D chest_albedo : source_color, filter_linear_mipmap;
uniform sampler2D chest_normal : hint_normal, filter_linear_mipmap;
uniform sampler2D chest_orm : hint_default_white, filter_linear_mipmap;
uniform sampler2D chest_mask : hint_default_black, filter_linear_mipmap;

uniform bool legs_on = false;
uniform sampler2D legs_albedo : source_color, filter_linear_mipmap;
uniform sampler2D legs_normal : hint_normal, filter_linear_mipmap;
uniform sampler2D legs_orm : hint_default_white, filter_linear_mipmap;
uniform sampler2D legs_mask : hint_default_black, filter_linear_mipmap;

uniform bool feet_hide_on = false;   // (boots worn: their own mesh replaces the shins and feet)
uniform sampler2D feet_hide : hint_default_black, filter_nearest;
uniform bool hands_hide_on = false;  // (gloves worn: their own mesh replaces the hands and wrists)
uniform sampler2D hands_hide : hint_default_black, filter_nearest;
uniform bool head_hide_on = false;   // (a hood worn: the elves' long ears tucked under it)
uniform sampler2D head_hide : hint_default_black, filter_nearest;

// The hero's look (Appearance): the skin recoloured from its own typical colour (skin_ref) to skin_tone (both
// sRGB), only where the texel is skin (light and warm: not the underwear); then the painted skin detail
// (freckles, scars, war paint: rgb = a colour multiplier / 2, a = how much), under every outfit piece.
uniform bool tone_on = false;
uniform vec3 skin_tone = vec3(0.85, 0.63, 0.47);
uniform vec3 skin_ref = vec3(0.66, 0.45, 0.31);
uniform bool detail_on = false;
uniform sampler2D detail_tex : hint_default_black, filter_linear_mipmap;

uniform float glow = 0.12;      // (CharModel.stylize: a soft glow of the colours, a rim light)
uniform float rim_amount = 0.3;
uniform float rim_tint_amount = 0.5;

void fragment() {
	if ((feet_hide_on && texture(feet_hide, UV).r > 0.5) || (hands_hide_on && texture(hands_hide, UV).r > 0.5)
			|| (head_hide_on && texture(head_hide, UV).r > 0.5)) {
		discard;
	}
	vec3 alb = texture(skin_albedo, UV).rgb;
	vec3 nrm = has_skin_normal ? texture(skin_normal, UV).rgb : vec3(0.5, 0.5, 1.0);
	float rough = texture(skin_rough, UV).r;
	float ao = 1.0;
	if (tone_on) {
		vec3 sr = pow(alb, vec3(1.0 / 2.2));
		float lum = dot(sr, vec3(0.299, 0.587, 0.114));
		float w = smoothstep(0.24, 0.36, lum) * smoothstep(0.05, 0.14, sr.r - sr.b);
		vec3 ratio = pow(skin_tone, vec3(2.2)) / max(pow(skin_ref, vec3(2.2)), vec3(0.01));
		alb = mix(alb, alb * ratio, w);
	}
	if (detail_on) {
		vec4 d = texture(detail_tex, UV);
		alb = mix(alb, alb * d.rgb * 2.0, d.a);
	}
	if (legs_on) {
		float m = texture(legs_mask, UV).g;
		vec3 o = texture(legs_orm, UV).rgb;
		alb = mix(alb, texture(legs_albedo, UV).rgb, m);
		nrm = mix(nrm, texture(legs_normal, UV).rgb, m);
		rough = mix(rough, o.g, m);
		ao = mix(ao, o.r, m);
	}
	if (chest_on) {
		float m = texture(chest_mask, UV).r;
		vec3 o = texture(chest_orm, UV).rgb;
		alb = mix(alb, texture(chest_albedo, UV).rgb, m);
		nrm = mix(nrm, texture(chest_normal, UV).rgb, m);
		rough = mix(rough, o.g, m);
		ao = mix(ao, o.r, m);
	}
	ALBEDO = alb;
	NORMAL_MAP = nrm;
	ROUGHNESS = rough;
	AO = ao;
	AO_LIGHT_AFFECT = 0.4;
	RIM = rim_amount;
	RIM_TINT = rim_tint_amount;
	EMISSION = alb * glow;
}
