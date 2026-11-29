class_name Atmosphere
extends Node3D
## The open world's air and mood. Every part of the map has a mood (golden open farmland, the village,
## green-gold oak woods, the misty jungle). Moods are blended by where
## the hero stands, like the day/night blend, and each one tints the haze, fog, sunlight, ambient light
## and sky (HubWorld._tick_sky mixes them in with mix()) and brings its own life to the air:
##   fluff      dandelion seeds drifting on the breeze (farm, village)
##   leaves     leaves tumbling down from the canopy (woods)
##   fireflies  blinking glow-flies in the jungle shade
##   rays       sunbeams slanting through gaps in the canopy (woods, jungle)
## Textures: art/tex/atmos.py → assets/env/atmos/. `--perfoff=atmos` hides it all.

const MOODS := {
	"farm": {   # a warm, golden afternoon over open country
		"haze": Color(0.92, 0.86, 0.72), "fog": 0.0024, "vol_c": Color(1.0, 0.93, 0.8), "vol": 0.004,
		"sun_c": Color(1.0, 0.9, 0.72), "sun_e": 1.45, "pitch": -42.0,
		"amb_c": Color(0.78, 0.77, 0.74), "amb_e": 0.8, "sat": 1.14,
		"horizon": Color(0.93, 0.87, 0.74), "top": Color(0.24, 0.46, 0.82),
		"fluff": 1.0,
	},
	"village": {
		"haze": Color(0.94, 0.85, 0.7), "fog": 0.0022, "vol_c": Color(1.0, 0.92, 0.78), "vol": 0.004,
		"sun_c": Color(1.0, 0.88, 0.7), "sun_e": 1.45, "pitch": -42.0,
		"amb_c": Color(0.8, 0.76, 0.72), "amb_e": 0.82, "sat": 1.12,
		"horizon": Color(0.95, 0.86, 0.72), "top": Color(0.25, 0.46, 0.8),
		"fluff": 0.55,
	},
	"woods": {   # green-gold air under the oaks, beams of sun through the leaves
		"haze": Color(0.66, 0.76, 0.56), "fog": 0.0036, "vol_c": Color(0.94, 0.95, 0.76), "vol": 0.013,
		"sun_c": Color(1.0, 0.91, 0.68), "sun_e": 1.5, "pitch": -48.0,
		"amb_c": Color(0.56, 0.68, 0.5), "amb_e": 0.78, "sat": 1.12,
		"rays": 1.0, "leaves": 1.0, "fluff": 0.2,
	},
	"jungle": {   # steamy blue-green shade, mist in the air, fireflies
		"haze": Color(0.5, 0.68, 0.62), "fog": 0.0055, "vol_c": Color(0.82, 0.95, 0.88), "vol": 0.02,
		"sun_c": Color(0.96, 1.0, 0.8), "sun_e": 1.4, "pitch": -56.0,
		"amb_c": Color(0.48, 0.66, 0.6), "amb_e": 0.8, "sat": 1.08,
		"horizon": Color(0.7, 0.85, 0.82),
		"rays": 0.8, "fireflies": 1.0, "leaves": 0.35,
	},
}
const FX := ["fluff", "leaves", "fireflies"]
const RAY_GLOW := 0.65    # brightness of the shafts at full woods mood and daylight
const RAY_LIGHT := 9.0    # energy of the pool of light each gap throws on the ground

var _hub: HubWorld
var _areas: Array = []      # [mood, Vector2 centre, radius, falloff]
var _lines: Array = []      # [mood, PackedVector2Array, half width, falloff]
var _fx: Dictionary = {}    # kind -> GPUParticles3D
var _fx_amt: Dictionary = {}
var _ray_m: ShaderMaterial
var vals: Dictionary = {}   # the last mixed values (HubWorld._tick_sky)
var rays_on := true:         # (dev: --perfoff=rays)
	set(on):
		rays_on = on
		for r in _rays:
			(r as Node3D).visible = on
		for l in _ray_lights:
			(l as Node3D).visible = on and _ray_k > 0.02
var _rays: Array = []
var _ray_lights: Array = []   # SpotLight3D per gap: the pool of sunlight on the ground
var _ray_k := 0.0


func setup(hub: HubWorld) -> void:
	_hub = hub
	name = "Atmosphere"
	# Where each mood lives
	if hub.farm != null:
		add_area("farm", Vector2(hub.farm.position.x, hub.farm.position.z), FarmRegion.FARM_RADIUS + 10.0, 50.0)
	for r in hub.regions:
		if r is PlaceRegion:
			var pr := r as PlaceRegion
			var rad := float(pr.spec.get("radius", float(pr.spec.get("size", [80.0])[0]) * 0.5))
			var c := Vector2(pr.position.x, pr.position.z)
			match String(pr.spec.get("type", "")):
				"village":
					add_area("village", c, rad, 40.0)
				"jungle":
					add_area("jungle", c, rad, 40.0)
	_build_fx()


func add_area(mood: String, c: Vector2, r: float, fall: float) -> void:
	_areas.append([mood, c, r, fall])


func add_line(mood: String, pts: PackedVector2Array, half: float, fall: float) -> void:
	_lines.append([mood, pts, half, fall])


## How strongly each mood holds at a hub-local point (weights sum to at most 1). Open country that no
## mood claims takes the farm's golden light, as strongly as there is daylight.
func weights(p: Vector3, daylight: float) -> Dictionary:
	var q := Vector2(p.x, p.z)
	var w := {}
	for a in _areas:
		var k := 1.0 - smoothstep(float(a[2]), float(a[2]) + float(a[3]), q.distance_to(a[1]))
		w[a[0]] = maxf(float(w.get(a[0], 0.0)), k)
	for l in _lines:
		var pts: PackedVector2Array = l[1]
		var best := INF
		for i in pts.size() - 1:
			best = minf(best, q.distance_to(Geometry2D.get_closest_point_to_segment(q, pts[i], pts[i + 1])))
		var k := 1.0 - smoothstep(float(l[2]), float(l[2]) + float(l[3]), best)
		w[l[0]] = maxf(float(w.get(l[0], 0.0)), k)
	var tot := 0.0
	for m in w.keys():
		if float(w[m]) <= 0.001:
			w.erase(m)
		else:
			tot += float(w[m])
	if tot > 1.0:
		for m in w:
			w[m] = float(w[m]) / tot
		tot = 1.0
	if tot < 1.0 and daylight > 0.0:
		w["farm"] = float(w.get("farm", 0.0)) + (1.0 - tot) * daylight
	return w


## The base (day/night) values with the moods' own mixed in by weight. Keys a mood leaves out keep the base.
static func mix(v: Dictionary, w: Dictionary) -> Dictionary:
	var tot := 0.0
	for m in w:
		tot += float(w[m])
	var out := {}
	for key in v:
		var acc: Variant = v[key] * (1.0 - tot)
		for m in w:
			acc += (MOODS[m] as Dictionary).get(key, v[key]) * float(w[m])
		out[key] = acc
	return out


## Base values for the effect keys (HubWorld adds them to the light/fog values before mix()).
static func fx_base() -> Dictionary:
	var d := {"rays": 0.0}
	for k in FX:
		d[k] = 0.0
	return d


## Called once the mixed values change: particle amounts and beam brightness.
func apply(v: Dictionary, daylight: float) -> void:
	vals = v
	for k in FX:
		var a := clampf(float(v.get(k, 0.0)), 0.0, 1.0)
		var e: GPUParticles3D = _fx.get(k)
		if e == null or absf(a - float(_fx_amt.get(k, -1.0))) < 0.01:
			continue
		_fx_amt[k] = a
		e.amount_ratio = a
		e.emitting = a > 0.02
		e.visible = a > 0.02 or e.emitting
	if _ray_m != null:
		var k := clampf(float(v.get("rays", 0.0)), 0.0, 1.0) * daylight
		var c: Color = v.get("sun_c", Color(1, 0.92, 0.7))
		_ray_m.set_shader_parameter("strength", k * RAY_GLOW)
		_ray_m.set_shader_parameter("color", c)
		if absf(k - _ray_k) > 0.005 or k == 0.0:
			_ray_k = k
			for sp in _ray_lights:
				var l := sp as SpotLight3D
				l.light_energy = k * RAY_LIGHT * float(l.get_meta("e"))
				l.light_color = c
				l.visible = k > 0.02 and rays_on


## Every frame: the particle boxes follow the camera (a little ahead of it).
func tick(cam: Camera3D, _d: float) -> void:
	if cam == null or not visible:
		return
	var cp := cam.global_position
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.ZERO
	for k in _fx:
		var e: GPUParticles3D = _fx[k]
		if e.emitting:
			e.global_position = cp + fwd * float(e.get_meta("ahead")) + Vector3(0, float(e.get_meta("up")), 0)


# ------------------------------------------------------------------ particles

func _build_fx() -> void:
	var leaves := load("res://assets/env/atmos/leaves.png") as Texture2D
	var motes := load("res://assets/env/atmos/motes.png") as Texture2D
	# kind: [texture, cell, glow, tumble, amount, lifetime, size, box, ahead, up, dir, spread, vmin, vmax,
	#        gravity, turbulence, spin (deg/s), colours]
	_add_fx("fluff", motes, 0, false, 0.0, 70, 14.0, 0.2, Vector3(22, 5, 22), 10.0, 2.5,
		Vector3(1, 0.25, 0.4), 30.0, 0.35, 0.8, Vector3(0, -0.02, 0), 0.5, 30.0,
		[Color(1, 1, 0.95, 0), Color(1, 0.98, 0.9, 0.9), Color(1, 0.98, 0.9, 0.9), Color(1, 1, 0.95, 0)])
	_add_fx("leaves", leaves, -1, false, 1.0, 60, 12.0, 0.26, Vector3(18, 3, 18), 8.0, 9.0,
		Vector3(0.35, -1, 0.15), 25.0, 0.5, 0.9, Vector3.ZERO, 0.9, 120.0,
		[Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	_add_fx("fireflies", motes, 3, true, 0.0, 55, 7.0, 0.16, Vector3(20, 1.6, 20), 8.0, 1.4,
		Vector3(0, 0.2, 0), 180.0, 0.1, 0.45, Vector3.ZERO, 1.2, 0.0,
		[Color(0.8, 1, 0.3, 0), Color(1.6, 2.0, 0.5, 1), Color(0.8, 1, 0.3, 0.1), Color(1.6, 2.0, 0.5, 1),
			Color(0.8, 1, 0.3, 0), Color(0.8, 1, 0.3, 0), Color(1.6, 2.0, 0.5, 1), Color(0.8, 1, 0.3, 0)])


func _add_fx(kind: String, tex: Texture2D, cell: int, glow: bool, tumble: float, amount: int, life: float,
		size: float, box: Vector3, ahead: float, up: float, dir: Vector3, spread: float, vmin: float, vmax: float,
		grav: Vector3, turb: float, spin: float, colors: Array) -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/atmos_glow.gdshader" if glow else "res://shaders/atmos_mote.gdshader")
	m.set_shader_parameter("atlas", tex)
	m.set_shader_parameter("cell", cell)
	m.set_shader_parameter("tumble", tumble)
	m.set_shader_parameter("near_fade", 3.5 if kind == "fluff" else 1.6)   # (no big flat cards up against the lens)
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = m
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = box
	pm.direction = dir.normalized()
	pm.spread = spread
	pm.initial_velocity_min = vmin
	pm.initial_velocity_max = vmax
	pm.gravity = grav
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.angular_velocity_min = -spin
	pm.angular_velocity_max = spin
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	pm.color_ramp = Vfx.ramp(colors)
	if turb > 0.0:
		pm.turbulence_enabled = true
		pm.turbulence_noise_strength = turb
		pm.turbulence_noise_scale = 4.0
		pm.turbulence_noise_speed = Vector3(0.2, 0.1, 0.2)
		pm.turbulence_influence_min = 0.05
		pm.turbulence_influence_max = 0.15
	var e := GPUParticles3D.new()
	e.name = "fx_" + kind
	e.amount = amount
	e.lifetime = life
	e.preprocess = life
	e.local_coords = false
	e.process_material = pm
	e.draw_pass_1 = q
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.visibility_aabb = AABB(-box - Vector3(12, 14, 12), (box + Vector3(12, 14, 12)) * 2.0)
	e.amount_ratio = 0.0
	e.emitting = false
	e.visible = false
	e.set_meta("ahead", ahead)
	e.set_meta("up", up)
	add_child(e)
	_fx[kind] = e


# ------------------------------------------------------------------ sunbeams

## Sunbeams under the big trees of the woods and the jungle, slanting along the mood's sun. Each gap in a
## crown pours a fan of shafts (shaders/light_ray.gdshader) and lights a pool on the ground below with a
## shadowless SpotLight3D, so the hero, grass and roots under it light up too.
## trees: [Vector2 hub-local position, scale, name] of every placed canopy tree.
func build_rays(trees: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	_ray_m = ShaderMaterial.new()
	_ray_m.shader = load("res://shaders/light_ray.gdshader")
	_ray_m.set_shader_parameter("ray_tex", load("res://assets/env/atmos/ray.png"))
	var count := 0
	trees = trees.duplicate()
	var shuffle := RandomNumberGenerator.new()
	shuffle.seed = 99
	for i in range(trees.size() - 1, 0, -1):   # (spread the beams over the whole wood, not its first trees)
		var k := shuffle.randi_range(0, i)
		var tmp: Variant = trees[i]
		trees[i] = trees[k]
		trees[k] = tmp
	for t in trees:
		if count >= MAX_GAPS:
			break
		var q: Vector2 = t[0]
		var w := weights(Vector3(q.x, 0, q.y), 0.0)
		var mood := ""
		for m in ["woods", "jungle"]:
			if float(w.get(m, 0.0)) > 0.6:
				mood = m
		if mood == "" or rng.randf() > (0.12 if mood == "woods" else 0.07):
			continue
		var s := float(t[1])
		var jungle := String(t[2]).contains("jungle")
		var md: Dictionary = MOODS[mood]
		var to_sun := Basis.from_euler(Vector3(deg_to_rad(float(md["pitch"])), deg_to_rad(-35.0), 0.0)).z.normalized()
		# The light comes in through a gap inside this tree's crown and slants down from there
		var ang := rng.randf() * TAU
		var top2 := q + Vector2(cos(ang), sin(ang)) * rng.randf_range(1.0, 4.5 if jungle else 5.0) * s
		var top_y := WorldTerrain.height(top2.x, top2.y) + (rng.randf_range(10.0, 12.5) if jungle else rng.randf_range(6.5, 9.0)) * s
		var g := top2 - Vector2(to_sun.x, to_sun.z) * (top_y / to_sun.y)
		var gy := WorldTerrain.height(g.x, g.y)
		var length := (top_y - gy) / to_sun.y
		if length < 5.0:
			continue
		var broad := rng.randf() < 0.4   # (now and then a big gap pours a wide fan)
		var gap := rng.randf_range(0.5, 0.9) * s * (1.8 if broad else 1.0)
		var top := Vector3(top2.x, top_y, top2.y)
		var root := Node3D.new()
		root.position = top
		add_child(root)
		var mi := MeshInstance3D.new()
		mi.mesh = _ray_bundle(rng, -to_sun, length, gap, broad)
		mi.material_override = _ray_m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 4.0
		mi.visibility_range_end = 80.0
		root.add_child(mi)
		# The sunlit pool on the ground: a soft spot down the beam, as wide as the fan where it lands
		var sp := SpotLight3D.new()
		sp.shadow_enabled = false
		sp.light_specular = 0.15
		sp.spot_range = length + 6.0
		sp.spot_attenuation = 0.15
		var foot := gap * 1.6 + length * 0.07
		sp.spot_angle = rad_to_deg(atan(foot / length)) * 1.25
		sp.spot_angle_attenuation = 1.6
		sp.light_volumetric_fog_energy = 1.4
		sp.distance_fade_enabled = true
		sp.distance_fade_begin = 50.0
		sp.distance_fade_length = 20.0
		sp.set_meta("e", rng.randf_range(0.8, 1.2) * (1.25 if broad else 1.0))
		root.add_child(sp)
		sp.basis = Basis.looking_at(-to_sun)
		_ray_lights.append(sp)
		_rays.append(root)
		count += 1
	print("[world] atmosphere: %d sunbeam gaps" % count)


const MAX_GAPS := 12


## One gap's beams: a fan of shafts (and one wide faint haze shaft round them) spreading from points in the
## gap along dir, plus the glow in the leaves. See shaders/light_ray.gdshader for the vertex layout.
static func _ray_bundle(rng: RandomNumberGenerator, dir: Vector3, length: float, gap: float, broad: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	var side := dir.cross(Vector3.UP).normalized()
	var fwd := side.cross(dir).normalized()
	var n := rng.randi_range(4, 6) if broad else rng.randi_range(2, 4)
	var spread := 0.11 if broad else 0.07   # (radians the fan opens up by)
	for i in n + 1:
		var haze := i == n
		var o := Vector2.ZERO if haze else Vector2(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6)) * gap
		var start := side * o.x + fwd * o.y
		# Shafts lean away from the gap's middle so the fan opens toward the ground
		var tilt := Vector2(o.x / maxf(gap, 0.01), o.y / maxf(gap, 0.01)) * spread
		var d := (dir + side * tilt.x + fwd * tilt.y + side * rng.randf_range(-0.02, 0.02)).normalized()
		var hw0: float
		var hw1: float
		var k: float
		if haze:
			hw0 = gap * 1.5
			hw1 = gap * 1.5 + length * spread * 1.2
			k = 0.3
		else:
			hw0 = rng.randf_range(0.18, 0.45) * gap
			hw1 = hw0 * rng.randf_range(1.6, 2.4) + length * 0.015
			k = rng.randf_range(0.45, 1.0)
		var sd := rng.randf()
		var l := length * rng.randf_range(1.0, 1.1) + 2.0   # (a little into the ground; the depth fade hides it)
		var a := start
		var b := start + d * l
		var segs := 4   # (so the shaft can widen smoothly)
		for j in segs:
			var t0 := float(j) / segs
			var t1 := float(j + 1) / segs
			var p0 := a.lerp(b, t0)
			var p1 := a.lerp(b, t1)
			var w0 := lerpf(hw0, hw1, t0)
			var w1 := lerpf(hw0, hw1, t1)
			var vs := [[p0, Vector2(0, t0), w0], [p0, Vector2(1, t0), w0], [p1, Vector2(1, t1), w1],
				[p0, Vector2(0, t0), w0], [p1, Vector2(1, t1), w1], [p1, Vector2(0, t1), w1]]
			for v in vs:
				st.set_normal(d)
				st.set_uv(v[1])
				st.set_custom(0, Color(v[2], k, sd, 0.0))
				st.add_vertex(v[0])
	# The bright gap in the leaves where it all comes in
	var gs := gap * (2.2 if broad else 1.8)
	var gseed := rng.randf()
	for uv in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
		st.set_normal(dir)
		st.set_uv(uv)
		st.set_custom(0, Color(gs, 0.7, gseed, 1.0))
		st.add_vertex(dir * gap * 0.6)
	return st.commit()
