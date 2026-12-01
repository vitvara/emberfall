class_name VillageLife
extends Node3D
## V1: the cheap life pass for a village (PrologueWorld calls add_village once each is built):
##   chimney smoke   a soft grey plume over each chimney cap (at most SMOKE_MAX per village)
##   window glow     at most GLOW_MAX warm lights outside the windows nearest the square
##   villagers       the named people who stand alone drift a few metres out along their gaze and back
##   animals         a Shiba Inu (Ultimate Animated Animal Pack, assets/models/animals) wanders the square
## Everything is driven from here, only near the hero (ACTIVE_R); nothing here is solid or gameplay.

const SMOKE_MAX := 10
const GLOW_MAX := 4
const ACTIVE_R := 70.0
const DOG := "res://assets/models/animals/ShibaInu.fbx"
const DOG_SCALE := 0.22

var world: HubWorld
var _walkers: Array = []   # {u: Unit, home: Vector2, yaw: float, t: float, state: int, to: Vector2, from: Vector2}
var _animals: Array = []   # {n: Node3D, c: Vector2, r: float, spd: float, to: Vector2, t: float, kind: String, head: Node3D, ph: float}


func setup(w: HubWorld) -> VillageLife:
	world = w
	return self


## `placed` is the village's kit transforms ("piece|cx|cz" → [Transform3D]); `solo` its lone named people.
func add_village(v: Dictionary, node: Node3D, placed: Dictionary, solo: Array) -> void:
	var c: Vector2 = v["centre"]
	var caps: Array = []
	var wins: Array = []
	for key in placed:
		var piece := String(key).get_slice("|", 0)
		if piece == "chimney_cap":
			caps.append_array(placed[key])
		elif piece.begins_with("window"):
			wins.append_array(placed[key])
	var by_c := func(a: Transform3D, b: Transform3D) -> bool:
		return Vector2(a.origin.x, a.origin.z).distance_to(c) < Vector2(b.origin.x, b.origin.z).distance_to(c)
	caps.sort_custom(by_c)
	wins.sort_custom(by_c)
	for i in mini(caps.size(), SMOKE_MAX):
		node.add_child(_smoke((caps[i] as Transform3D).origin + Vector3(0, 0.3, 0)))
	for i in mini(wins.size(), GLOW_MAX):
		var xf: Transform3D = wins[i]
		var l := OmniLight3D.new()
		l.position = xf.origin + xf.basis.z.normalized() * 0.9 + Vector3(0, 0.2, 0)
		l.light_color = Color(1.0, 0.7, 0.35)
		l.light_energy = 0.7
		l.omni_range = 4.5
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 35.0
		l.distance_fade_length = 12.0
		node.add_child(l)
	for u in solo:
		add_walker(u)
	var h := hash(String(v["id"]))
	_add_animal(node, c, 8.0, h + 99)


func add_walker(u: Unit) -> void:
	_walkers.append({"u": u, "home": _xz(u), "yaw": u.rotation.y, "t": randf_range(2.0, 12.0),
		"state": 0, "to": Vector2.ZERO, "from": Vector2.ZERO})


func _smoke(at: Vector3) -> GPUParticles3D:
	var p := Vfx.emitter({"amount": 10, "lifetime": 5.5, "one_shot": false, "direction": Vector3.UP, "spread": 10.0,
		"vmin": 0.5, "vmax": 0.9, "gravity": Vector3(0.25, 0.1, 0.0), "size": 1.8, "grow": true, "shader": "smoke",
		"sphere": 0.12, "colors": [Color(0.75, 0.74, 0.72, 0.0), Color(0.78, 0.77, 0.75, 0.85), Color(0.6, 0.6, 0.6, 0.0)]})
	p.position = at
	p.visibility_range_end = 110.0
	return p


# ------------------------------------------------------------------ animals

func _add_animal(node: Node3D, c: Vector2, r: float, seed_k: int) -> void:
	if not ResourceLoader.exists(DOG):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(seed_k)
	var n := Node3D.new()
	var model: Node3D = (load(DOG) as PackedScene).instantiate()
	model.scale = Vector3.ONE * DOG_SCALE
	model.rotation.y = PI   # (the model faces +Z, the walk heads down -Z)
	n.add_child(model)
	var ap: AnimationPlayer = null
	for x in model.find_children("*", "AnimationPlayer", true, false):
		ap = x
	var a := {"n": n, "c": c, "r": r, "spd": 1.1, "ap": ap,
		"t": rng.randf_range(0.5, 4.0), "ph": 0.0, "to": Vector2.ZERO, "moving": false, "clip": ""}
	var p := _pick(c, r, c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.0, r), 0.0)
	if p.x == INF:
		n.queue_free()
		return
	n.position = Vector3(p.x, PrologueData.walk_y(p.x, p.y), p.y)
	n.rotation.y = rng.randf() * TAU
	node.add_child(n)
	a["to"] = p
	_animals.append(a)
	_clip(a, "Idle")


func _clip(a: Dictionary, name: String) -> void:
	var ap: AnimationPlayer = a["ap"]
	if ap == null or a["clip"] == name:
		return
	a["clip"] = name
	var full := "AnimalArmature|" + name
	if ap.has_animation(full):
		ap.get_animation(full).loop_mode = Animation.LOOP_LINEAR
		ap.play(full, 0.25)


## A free, walkable point within r of c, reachable from `from` (no house or tree on the way); INF if none found.
func _pick(c: Vector2, r: float, from: Vector2, min_d: float) -> Vector2:
	for i in 12:
		var p := c + Vector2.from_angle(randf() * TAU) * r * sqrt(randf())
		if p.distance_to(from) >= min_d and _free(from, p):
			return p
	return Vector2(INF, INF)


## Clear to walk from a to b: walkable ground and no blocker within reach (the walker's own disc at `a` aside).
func _free(a: Vector2, b: Vector2) -> bool:
	for i in range(1, 5):
		var q := a.lerp(b, i / 4.0)
		if not PrologueData.walkable(q.x, q.y):
			return false
		for bl in world._blockers_near(q):
			if (bl[0] as Vector2).distance_to(a) < 0.1 and (bl[1] as Vector2).distance_to(a) < 0.1:
				continue
			var s: Vector2 = bl[0]
			var ab: Vector2 = bl[1] - s
			var t := 0.0
			if ab.length_squared() > 0.0001:
				t = clampf((q - s).dot(ab) / ab.length_squared(), 0.0, 1.0)
			if q.distance_to(s + ab * t) < float(bl[2]) + 0.5:
				return false
	return true


static func _xz(u: Node3D) -> Vector2:
	return Vector2(u.position.x, u.position.z)


# ------------------------------------------------------------------ tick

func _process(delta: float) -> void:
	if world == null or world.player == null:
		return
	var pp := Vector2(world.player.position.x, world.player.position.z)
	delta = minf(delta, 0.1)
	for a in _animals:
		var n: Node3D = a["n"]
		if pp.distance_to(Vector2(n.position.x, n.position.z)) < ACTIVE_R:
			_tick_animal(a, delta)
	_walkers = _walkers.filter(func(w): return is_instance_valid(w["u"]))   # (townsfolk are freed when the hero leaves)
	for w in _walkers:
		var u: Unit = w["u"]
		if is_instance_valid(u) and pp.distance_to(_xz(u)) < ACTIVE_R:
			_tick_walker(w, delta)


func _tick_animal(a: Dictionary, delta: float) -> void:
	var n: Node3D = a["n"]
	var here := Vector2(n.position.x, n.position.z)
	if not a["moving"]:
		a["t"] -= delta
		if a["t"] <= 0.0:
			var p := _pick(a["c"], a["r"], here, 2.0)
			if p.x < INF:
				a["to"] = p
				a["moving"] = true
				_clip(a, "Walk")
			else:
				a["t"] = 2.0
		return
	var to: Vector2 = a["to"]
	var d := to - here
	if d.length() < 0.2:
		a["moving"] = false
		a["t"] = randf_range(4.0, 12.0)
		_clip(a, ["Idle", "Idle", "Idle_2", "Eating"][randi() % 4])
		return
	here += d.normalized() * minf(a["spd"] * delta, d.length())
	n.position = Vector3(here.x, PrologueData.walk_y(here.x, here.y), here.y)
	n.rotation.y = lerp_angle(n.rotation.y, PrologueWorld._yaw_to(here, to), clampf(delta * 6.0, 0.0, 1.0))


func _tick_walker(w: Dictionary, delta: float) -> void:
	var u: Unit = w["u"]
	var here := _xz(u)
	match int(w["state"]):
		0:   # standing about
			w["t"] -= delta
			if w["t"] <= 0.0:
				var dir := Vector2(-sin(w["yaw"]), -cos(w["yaw"]))   # the gaze (-Z)
				var p := Vector2(INF, INF)
				for i in 6:
					var q: Vector2 = (w["home"] as Vector2) + dir.rotated(randf_range(-0.7, 0.7)) * randf_range(2.0, 4.0)
					if _free(w["home"], q):
						p = q
						break
				if p.x < INF:
					w["to"] = p
					w["state"] = 1
				else:
					w["t"] = 10.0
		1, 3:   # out (1) or back home (3)
			var to: Vector2 = w["to"]
			var d := to - here
			if d.length() < 0.1:
				if int(w["state"]) == 1:
					w["state"] = 2
					w["t"] = randf_range(2.0, 5.0)
				else:
					u.rotation.y = w["yaw"]
					w["state"] = 0
					w["t"] = randf_range(10.0, 25.0)
				return
			here += d.normalized() * minf(1.05 * delta, d.length())
			u.position = Vector3(here.x, PrologueData.walk_y(here.x, here.y), here.y)
			u.rotation.y = lerp_angle(u.rotation.y, PrologueWorld._yaw_to(here, to), clampf(delta * 8.0, 0.0, 1.0))
		2:   # a pause out there, then home
			w["t"] -= delta
			if w["t"] <= 0.0:
				w["to"] = w["home"]
				w["state"] = 3
