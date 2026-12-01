class_name Strollers
extends RefCounted
## The walkers of one village (pure logic, so a heat map can run it without the game): each follows a route
## along the village roads from the rim, through the square, out to another rim (and back), at a walking pace.
## Crossing the square most of them step off to a spot 4-9 m from the well and stand there a while (so the
## centre is the most crowded part), and anywhere else they now and then stop for a few seconds. PrologueWorld
## moves a Unit to `pos` (while the hero is near); nothing else depends on them.
##   entry: {route, s, dir, speed, state "walk"/"detour"/"stand"/"back", t, pos, heading, moving, idle, lat, goal, ret, resume}

const RIM := 90.0          # routes are cut to this distance from the centre
const SQUARE_IN := 4.5
const SQUARE_OUT := 9.0
const IDLES := ["Idle", "Idle_FoldArms", "Idle"]

var c: Vector2
var routes: Array = []   # {pts: PackedVector2Array (1 m apart), cs: arc length at the centre or -1}
var walkers: Array = []
var rng := RandomNumberGenerator.new()


static func make(v: Dictionary, count: int) -> Strollers:
	var s := Strollers.new()
	s.c = v["centre"]
	s.rng.seed = hash("stroll|" + String(v["id"]))
	s._routes(v)
	if s.routes.is_empty():
		return s
	for i in count:
		var r: int = i % s.routes.size()
		var route: Dictionary = s.routes[r]
		var len := float((route["pts"] as PackedVector2Array).size() - 1)
		var w := {"route": r, "s": s.rng.randf() * len, "dir": 1 if s.rng.randf() < 0.5 else -1,
			"speed": s.rng.randf_range(0.95, 1.2), "state": "walk", "t": 0.0, "pos": Vector2.ZERO, "heading": 0.0,
			"moving": true, "idle": "Idle", "lat": s.rng.randf_range(-0.7, 0.7), "goal": Vector2.ZERO,
			"ret": Vector2.ZERO, "resume": false}
		s.walkers.append(w)
		s._place(w)
	return s


func _routes(v: Dictionary) -> void:
	var centre_roads: Array = []
	var spurs: Array = []
	for r in PrologueData.layout.get("roads", []):
		if not String(r["kind"]) in ["main", "lane"]:
			continue
		var pts: PackedVector2Array = r["pts"]
		if pts.size() < 2:
			continue
		var near := false
		for p in pts:
			if p.distance_to(c) < RIM:
				near = true
				break
		if not near:
			continue
		var cut := PackedVector2Array()
		for p in pts:
			if p.distance_to(c) < RIM:
				cut.append(p)
		if cut.size() < 2:
			continue
		if cut[0].distance_to(c) < cut[cut.size() - 1].distance_to(c):
			cut.reverse()   # (outer end first)
		if cut[cut.size() - 1].distance_to(c) < 14.0:
			centre_roads.append(cut)
		else:
			spurs.append(cut)
	for i in centre_roads.size():
		for j in centre_roads.size():
			if i == j:
				continue
			var a: PackedVector2Array = _resample(centre_roads[i])
			var b: PackedVector2Array = _resample(centre_roads[j])
			b.reverse()
			var pts := a.duplicate()
			var cs := float(pts.size() - 1)
			pts.append_array(b)
			routes.append({"pts": pts, "cs": cs})
	for sp in spurs:
		routes.append({"pts": _resample(sp), "cs": -1.0})


static func _resample(p: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([p[0]])
	var need := 1.0
	for i in p.size() - 1:
		var a := p[i]
		var b := p[i + 1]
		var d := a.distance_to(b)
		if d < 0.0001:
			continue
		var off := 0.0
		while d - off >= need:
			off += need
			out.append(a.lerp(b, off / d))
			need = 1.0
		need -= d - off
	if out.size() < 2:
		out.append(p[p.size() - 1])
	return out


func _at(route: Dictionary, s: float) -> Array:
	var pts: PackedVector2Array = route["pts"]
	var i := clampi(int(floor(s)), 0, pts.size() - 2)
	var f := clampf(s - i, 0.0, 1.0)
	var p := pts[i].lerp(pts[i + 1], f)
	var d := (pts[i + 1] - pts[i]).normalized()
	return [p, d]


func _place(w: Dictionary) -> void:
	var r := _at(routes[w["route"]], w["s"])
	var d: Vector2 = r[1]
	w["pos"] = (r[0] as Vector2) + Vector2(-d.y, d.x) * float(w["lat"])
	w["heading"] = atan2(-d.x * w["dir"], -d.y * w["dir"])


func step(dt: float) -> void:
	for w in walkers:
		_step_one(w, dt)


func _step_one(w: Dictionary, dt: float) -> void:
	var route: Dictionary = routes[w["route"]]
	var pts: PackedVector2Array = route["pts"]
	var last := float(pts.size() - 1)
	match String(w["state"]):
		"walk":
			var prev: float = w["s"]
			w["s"] = prev + float(w["dir"]) * float(w["speed"]) * dt
			w["moving"] = true
			if float(w["s"]) <= 0.0 or float(w["s"]) >= last:   # (the rim: a breath, then back the way they came)
				w["s"] = clampf(w["s"], 0.0, last)
				w["dir"] = -int(w["dir"])
				_stand(w, rng.randf_range(2.0, 7.0), false)
			elif float(route["cs"]) > 0.0 and (prev - float(route["cs"])) * (float(w["s"]) - float(route["cs"])) <= 0.0 \
					and rng.randf() < 0.8:
				w["ret"] = w["pos"]
				w["goal"] = c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(SQUARE_IN, SQUARE_OUT)
				w["state"] = "detour"
			elif rng.randf() < dt / 50.0:
				_stand(w, rng.randf_range(4.0, 9.0), true)
			if w["state"] == "walk":
				_place(w)
		"detour", "back":
			var goal: Vector2 = w["goal"] if w["state"] == "detour" else w["ret"]
			var d: Vector2 = goal - (w["pos"] as Vector2)
			w["moving"] = true
			if d.length() < 0.3:
				if w["state"] == "detour":
					_stand(w, rng.randf_range(10.0, 30.0), true, true)
				else:
					w["state"] = "walk"
					_place(w)
			else:
				w["pos"] = (w["pos"] as Vector2) + d.normalized() * minf(float(w["speed"]) * dt, d.length())
				w["heading"] = atan2(-d.x, -d.y)
		"stand":
			w["moving"] = false
			w["t"] = float(w["t"]) - dt
			if float(w["t"]) <= 0.0:
				if w["resume"] and (w["pos"] as Vector2).distance_to(w["ret"]) > 0.5:
					w["state"] = "back"
				else:
					w["state"] = "walk"
					_place(w)


## Stand still for `secs`. `at_square`: face the well; otherwise keep facing along the road.
func _stand(w: Dictionary, secs: float, resume: bool, at_square := false) -> void:
	w["state"] = "stand"
	w["t"] = secs
	w["moving"] = false
	w["resume"] = at_square
	w["idle"] = IDLES[rng.randi() % IDLES.size()]
	if at_square:
		var d: Vector2 = c - (w["pos"] as Vector2)
		w["heading"] = atan2(-d.x, -d.y)
