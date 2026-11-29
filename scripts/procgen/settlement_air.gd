class_name SettlementAir
extends Node3D
## A generated settlement's light and air, graded per biome (docs/PROCGEN.md): sky, sun, ambient light,
## haze, volumetric fog and sunbeams all take the biome's mood, so each place has its own feeling:
## a golden meadow afternoon, an amber smoky autumn with a low sun, a cold misty highland, a violet
## dream-glade with mint light pouring through the trees. Values use HubWorld/Atmosphere's keys.
## Sunbeams are the game's (shaders/light_ray.gdshader + Atmosphere._ray_bundle + a SpotLight3D pool),
## poured through gaps in the crowns of the woods round the village.
##
##   var air := SettlementAir.new()
##   parent.add_child(air)
##   air.grade(env, sun, sky_material, biome)   # after Gfx.apply(env)
##   air.build_rays(ground)

const GRADE := {
	"meadow": {   # a warm, golden afternoon
		"top": Color("#3f7fd0"), "horizon": Color("#f0dcaa"),
		"haze": Color(0.95, 0.86, 0.68), "fog": 0.0026, "vol_c": Color(1.0, 0.9, 0.7), "vol": 0.006,
		"sun_c": Color(1.0, 0.88, 0.66), "sun_e": 1.5, "pitch": -38.0, "yaw": -35.0,
		"amb_c": Color(0.78, 0.8, 0.62), "amb_e": 0.8, "sat": 1.15, "contrast": 1.04, "glow": 0.4,
		"rays": 0.8, "ray_c": Color(1.0, 0.86, 0.55),
	},
	"hills": {    # green-gold air under the woods
		"top": Color("#3a74c0"), "horizon": Color("#cfe0c0"),
		"haze": Color(0.7, 0.8, 0.6), "fog": 0.0034, "vol_c": Color(0.92, 0.96, 0.74), "vol": 0.011,
		"sun_c": Color(1.0, 0.9, 0.66), "sun_e": 1.5, "pitch": -42.0, "yaw": -35.0,
		"amb_c": Color(0.56, 0.7, 0.52), "amb_e": 0.8, "sat": 1.12, "contrast": 1.04, "glow": 0.4,
		"rays": 1.0, "ray_c": Color(1.0, 0.92, 0.62),
	},
	"highland": { # cold blue-grey mist under a low, pale sun
		"top": Color("#4a6a9a"), "horizon": Color("#c4cedb"),
		"haze": Color(0.68, 0.74, 0.84), "fog": 0.005, "vol_c": Color(0.82, 0.88, 1.0), "vol": 0.016,
		"sun_c": Color(0.94, 0.92, 1.0), "sun_e": 1.25, "pitch": -28.0, "yaw": -35.0,
		"amb_c": Color(0.6, 0.66, 0.8), "amb_e": 0.88, "sat": 0.96, "contrast": 1.08, "glow": 0.35,
		"rays": 0.7, "ray_c": Color(0.85, 0.9, 1.0),
	},
	"coast": {    # bright, clear and salty: turquoise sky, high white sun
		"top": Color("#2a7fd8"), "horizon": Color("#c6ecf2"),
		"haze": Color(0.78, 0.9, 0.95), "fog": 0.0018, "vol_c": Color(0.9, 0.97, 1.0), "vol": 0.004,
		"sun_c": Color(1.0, 0.95, 0.82), "sun_e": 1.6, "pitch": -55.0, "yaw": -35.0,
		"amb_c": Color(0.7, 0.82, 0.88), "amb_e": 0.82, "sat": 1.18, "contrast": 1.02, "glow": 0.4,
		"rays": 0.5, "ray_c": Color(1.0, 0.96, 0.8),
	},
	"autumn": {   # amber smoke and a low copper sun raking through the trees
		"top": Color("#5d74b8"), "horizon": Color("#f4c48a"),
		"haze": Color(0.98, 0.72, 0.45), "fog": 0.0042, "vol_c": Color(1.0, 0.78, 0.5), "vol": 0.014,
		"sun_c": Color(1.0, 0.76, 0.45), "sun_e": 1.55, "pitch": -26.0, "yaw": -35.0,
		"amb_c": Color(0.82, 0.62, 0.5), "amb_e": 0.8, "sat": 1.2, "contrast": 1.06, "glow": 0.5,
		"rays": 1.2, "ray_c": Color(1.0, 0.72, 0.38),
	},
	"mystic": {   # a dream: violet dusk sky, lilac sun, mint shafts and teal mist
		"top": Color("#2a2a6e"), "horizon": Color("#c08ad8"),
		"haze": Color(0.6, 0.52, 0.86), "fog": 0.0032, "vol_c": Color(0.6, 0.95, 0.9), "vol": 0.012,
		"sun_c": Color(1.0, 0.78, 0.95), "sun_e": 1.2, "pitch": -30.0, "yaw": -35.0,
		"amb_c": Color(0.52, 0.56, 0.9), "amb_e": 0.9, "sat": 1.22, "contrast": 1.14, "glow": 0.65,
		"rays": 1.4, "ray_c": Color(0.6, 1.0, 0.88),
	},
}
const MAX_GAPS := 16
const RAY_LIGHT := Atmosphere.RAY_LIGHT
const RAY_GLOW := Atmosphere.RAY_GLOW

var g: Dictionary = {}
var gaps: Array = []   # [top of the beam, where it lands] per gap (for screenshots)
var _ray_m: ShaderMaterial


## Grade an environment, sun and sky to the biome (call after Gfx.apply, which resets the fog).
func grade(env: Environment, sun: DirectionalLight3D, sky_m: Material, biome: String) -> void:
	g = GRADE.get(biome, GRADE["hills"])
	env.fog_enabled = true
	env.fog_light_color = g["haze"]
	env.fog_density = g["fog"]
	env.fog_sky_affect = 0.25
	env.fog_aerial_perspective = 0.35
	env.volumetric_fog_albedo = g["vol_c"]
	env.volumetric_fog_density = g["vol"]
	env.ambient_light_color = g["amb_c"]
	env.ambient_light_energy = g["amb_e"]
	env.ambient_light_sky_contribution = 0.45
	env.adjustment_enabled = true
	env.adjustment_saturation = g["sat"]
	env.adjustment_contrast = g["contrast"]
	env.glow_intensity = g["glow"]
	sun.light_color = g["sun_c"]
	sun.light_energy = g["sun_e"]
	sun.rotation = Vector3(deg_to_rad(float(g["pitch"])), deg_to_rad(float(g["yaw"])), 0.0)
	if sky_m is ProceduralSkyMaterial:
		var sm := sky_m as ProceduralSkyMaterial
		sm.sky_top_color = g["top"]
		sm.sky_horizon_color = g["horizon"]
		sm.ground_horizon_color = g["horizon"]
		sm.ground_bottom_color = (g["horizon"] as Color).darkened(0.4)
	elif sky_m is ShaderMaterial:   # (the game's painted sky)
		(sky_m as ShaderMaterial).set_shader_parameter("top_color", g["top"])
		(sky_m as ShaderMaterial).set_shader_parameter("horizon_color", g["horizon"])
	if _ray_m != null:
		_ray_m.set_shader_parameter("strength", float(g["rays"]) * RAY_GLOW)
		_ray_m.set_shader_parameter("color", g["ray_c"])


## Sunbeams through gaps in the crowns of the woods round the village (and the odd big tree in it),
## slanting along the graded sun. Each gap gets a fan of shafts and a pool of light on the ground.
func build_rays(ground: SettlementGround) -> void:
	if g.is_empty():
		g = GRADE.get(ground.t.biome, GRADE["hills"])
	_ray_m = ShaderMaterial.new()
	_ray_m.shader = load("res://shaders/light_ray.gdshader")
	_ray_m.set_shader_parameter("ray_tex", load("res://assets/env/atmos/ray.png"))
	_ray_m.set_shader_parameter("strength", float(g["rays"]) * RAY_GLOW)
	_ray_m.set_shader_parameter("color", g["ray_c"])
	var rng := RandomNumberGenerator.new()
	rng.seed = ground.t.rseed + 407
	var to_sun := Basis.from_euler(Vector3(deg_to_rad(float(g["pitch"])), deg_to_rad(float(g["yaw"])), 0.0)).z.normalized()
	var c: Vector2 = ground.v.centre
	# Candidates: woods trees near the village edge, nearest first, spaced apart
	var cand: Array = []
	for e in ground.trees:
		var p: Vector3 = e[1]
		var q := Vector2(p.x, p.z)
		var dv := q.distance_to(c) - VillageGen.R
		if dv < -15.0 or dv > 70.0 or ground._woods_at(q.x, q.y) < 0.12:
			continue
		cand.append([dv + rng.randf() * 40.0, e])
	cand.sort_custom(func(a, b): return a[0] < b[0])
	var used: Array = []
	var heights := {}
	for ce in cand:
		if used.size() >= MAX_GAPS:
			break
		var e: Array = ce[1]
		var p: Vector3 = e[1]
		var q := Vector2(p.x, p.z)
		var close := false
		for u: Vector2 in used:
			if u.distance_to(q) < 14.0:
				close = true
				break
		if close:
			continue
		var nm := String(e[0])
		if not heights.has(nm):
			var info := SettlementGround.tree_mesh(nm, ground.t.biome)
			var box: AABB = (info[1] as Transform3D) * (info[0] as Mesh).get_aabb()
			heights[nm] = [box.end.y, maxf(box.size.x, box.size.z) * 0.5]
		var k := float(e[3])
		var top_h: float = heights[nm][0] * k
		var crown_r: float = heights[nm][1] * k
		if top_h < 5.0:
			continue
		var ang := rng.randf() * TAU
		var top2 := q + Vector2(cos(ang), sin(ang)) * rng.randf_range(0.15, 0.45) * crown_r
		var top_y := p.y + top_h * rng.randf_range(0.6, 0.78)
		var gnd := top2 - Vector2(to_sun.x, to_sun.z) * ((top_y - p.y) / to_sun.y)
		var gy := ground.t.h(gnd.x, gnd.y)
		var length := (top_y - gy) / to_sun.y
		if length < 4.0 or length > 40.0:
			continue
		used.append(q)
		gaps.append([Vector3(top2.x, top_y, top2.y), Vector3(gnd.x, gy, gnd.y)])
		var broad := rng.randf() < 0.4
		var gap := rng.randf_range(0.5, 0.9) * k * (1.8 if broad else 1.0)
		var root := Node3D.new()
		root.position = Vector3(top2.x, top_y, top2.y)
		add_child(root)
		var mi := MeshInstance3D.new()
		mi.mesh = Atmosphere._ray_bundle(rng, -to_sun, length, gap, broad)
		mi.material_override = _ray_m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 4.0
		mi.visibility_range_end = 90.0
		root.add_child(mi)
		var sp := SpotLight3D.new()
		sp.shadow_enabled = false
		sp.light_specular = 0.15
		sp.spot_range = length + 6.0
		sp.spot_attenuation = 0.15
		sp.spot_angle = rad_to_deg(atan((gap * 1.6 + length * 0.07) / length)) * 1.25
		sp.spot_angle_attenuation = 1.6
		sp.light_volumetric_fog_energy = 1.4
		sp.distance_fade_enabled = true
		sp.distance_fade_begin = 60.0
		sp.distance_fade_length = 20.0
		sp.light_color = g["ray_c"]
		sp.light_energy = float(g["rays"]) * RAY_LIGHT * rng.randf_range(0.8, 1.2) * (1.25 if broad else 1.0)
		root.add_child(sp)
		sp.basis = Basis.looking_at(-to_sun)
	print("  sunbeam gaps: %d" % used.size())
