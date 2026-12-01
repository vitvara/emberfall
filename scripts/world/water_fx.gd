class_name WaterFx
extends RefCounted
## Heroes in the water: each frame, which heroes stand in a river or the sea, where, which way and how fast
## they're moving, and the path they've waded (points every metre or so, with when they passed). The
## shader (shaders/water_ripples.gdshaderinc) lays the wake along that path, spreading and fading as it
## ages, with a bow wave at the legs, or a slow swell when they stand still. The water materials get it
## only while someone is in the water or a wake is still fading; otherwise they're told once to skip it
## (a uniform branch: no cost on land).
## Rivers are looked up from their segments in a 16 m grid; the sea is everything under SEA_Y.

const WADERS := 4
const TRAIL := 48          # path points the shader takes (RIPPLE_TRAIL), ours first
const LIFE := 2.4          # seconds a stretch of wake lasts (WAKE_LIFE)
const SPREAD := 1.3        # (WAKE_SPREAD)
const CELL := 16.0
const NEAR := 60.0         # other heroes further than this from ours make no waves

var hub: Node3D
var sea_y := -INF          # hub-local surface of the sea, when there is one
var _mats: Array[ShaderMaterial] = []
var _cells := {}           # Vector2i → [[a: Vector2, b: Vector2, ya, yb, half width]]
var _waders := PackedVector4Array()
var _vels := PackedVector4Array()
var _trail := PackedVector4Array()
var _clock := 0.0
var _on := false
var _state := {}           # instance id → {"prev", "wade", "dir", "spd", "surf", "pts": [Vector4 x, z, time, speed]}


static var _normal_tex: Texture2D


## Soft tiling ripple normals for the rivers (NoiseTexture2D baked as a normal map, mipmapped).
static func normal_tex() -> Texture2D:
	if _normal_tex == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.035
		n.fractal_octaves = 3
		n.fractal_gain = 0.45
		var t := NoiseTexture2D.new()
		t.noise = n
		t.seamless = true
		t.width = 256
		t.height = 256
		t.as_normal_map = true
		t.bump_strength = 6.0
		t.generate_mipmaps = true
		_normal_tex = t
	return _normal_tex


func _init(owner: Node3D) -> void:
	hub = owner
	_waders.resize(WADERS)
	_vels.resize(WADERS)
	_trail.resize(TRAIL)


## A water material to feed (river.gdshader, sea.gdshader).
func add_material(m: ShaderMaterial) -> void:
	_mats.append(m)
	m.set_shader_parameter("ripples_on", false)


## A river's centre line (hub-local x, z), its surface heights and half widths.
func add_river(pts: PackedVector2Array, ys: PackedFloat32Array, hws: PackedFloat32Array) -> void:
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var w := maxf(hws[k], hws[k + 1])
		var seg := [a, b, ys[k], ys[k + 1], w]
		var lo := Vector2i(floori((minf(a.x, b.x) - w) / CELL), floori((minf(a.y, b.y) - w) / CELL))
		var hi := Vector2i(floori((maxf(a.x, b.x) + w) / CELL), floori((maxf(a.y, b.y) + w) / CELL))
		for cx in range(lo.x, hi.x + 1):
			for cz in range(lo.y, hi.y + 1):
				var key := Vector2i(cx, cz)
				if not _cells.has(key):
					_cells[key] = []
				_cells[key].append(seg)


## The water's surface (hub-local y) at a hub-local point, or -INF on dry land.
func water_y(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := -INF
	var bd := INF
	for seg in _cells.get(Vector2i(floori(x / CELL), floori(z / CELL)), []):
		var a: Vector2 = seg[0]
		var ab: Vector2 = seg[1] - a
		var f := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var dd := p.distance_to(a + ab * f)
		if dd <= float(seg[4]) and dd < bd:
			bd = dd
			best = lerpf(float(seg[2]), float(seg[3]), f)
	if best == -INF and sea_y > -INF:
		best = sea_y
	return best


## movers: the heroes (Node3D) to make waves for, ours first.
func tick(movers: Array, delta: float) -> void:
	if _mats.is_empty():
		return
	_clock += delta
	var me: Vector3 = movers[0].global_position if not movers.is_empty() else Vector3.ZERO
	var used := 0
	var n := 0
	var seen := {}
	var box := Vector4(INF, INF, -INF, -INF)
	for u in movers:
		if used >= WADERS:
			break
		if not is_instance_valid(u) or (u as Node3D).global_position.distance_to(me) > NEAR:
			continue
		var gp: Vector3 = u.global_position
		var lp := hub.to_local(gp)
		var id: int = u.get_instance_id()
		seen[id] = true
		var st: Dictionary = _state.get(id, {})
		if st.is_empty():
			st = {"prev": gp, "wade": 0.0, "dir": Vector2(0, 1), "spd": 0.0, "surf": gp, "pts": []}
			_state[id] = st
		var wy := water_y(lp.x, lp.z)
		var depth := wy - lp.y
		var wet := depth > -0.08 and depth < 3.0
		var step := Vector2(gp.x - st["prev"].x, gp.z - st["prev"].z)
		st["prev"] = gp
		var spd := step.length() / maxf(delta, 0.001)
		if spd > 12.0:   # (a teleport, not a stride)
			spd = 0.0
		st["spd"] = lerpf(float(st["spd"]), spd, clampf(delta * 4.0, 0.0, 1.0))
		if spd > 0.3:
			var d: Vector2 = (st["dir"] as Vector2).lerp(step.normalized(), clampf(delta * 8.0, 0.0, 1.0))
			st["dir"] = d.normalized() if d.length() > 0.01 else step.normalized()
		st["wade"] = move_toward(float(st["wade"]), 1.0 if wet else 0.0, delta * (3.0 if wet else 1.5))
		if wet:
			st["surf"] = hub.to_global(Vector3(lp.x, wy, lp.z))
		# The path waded: a point every metre or so (further apart running), dropped once its wake has faded
		var pts: Array = st["pts"]
		while not pts.is_empty() and _clock - (pts[0] as Vector4).z > LIFE:
			pts.pop_front()
		var here := Vector2(gp.x, gp.z)
		var gap := maxf(1.0, float(st["spd"]) * 0.2)
		if wet and float(st["spd"]) > 0.5 and (pts.is_empty() or Vector2(pts[-1].x, pts[-1].y).distance_to(here) > gap):
			pts.append(Vector4(here.x, here.y, _clock, float(st["spd"])))
		# Into the shader's list: this hero's points (oldest first), then where they are now
		var k := float(used)
		var head := pts.duplicate()
		if wet and not pts.is_empty():
			head.append(Vector4(here.x, here.y, _clock, float(st["spd"])))
		for q: Vector4 in head:
			if n >= TRAIL:
				break
			_trail[n] = Vector4(q.x, q.y, q.z, k + clampf(q.w / 10.0, 0.0, 0.99))
			box = Vector4(minf(box.x, q.x), minf(box.y, q.y), maxf(box.z, q.x), maxf(box.w, q.y))
			n += 1
		if float(st["wade"]) <= 0.0 and head.is_empty():
			continue
		var surf: Vector3 = st["surf"] if wet else Vector3(gp.x, (st["surf"] as Vector3).y, gp.z)
		_waders[used] = Vector4(surf.x, surf.y, surf.z, float(st["wade"]))
		var dir: Vector2 = st["dir"]
		_vels[used] = Vector4(dir.x, dir.y, float(st["spd"]), 0.0)
		if float(st["wade"]) > 0.0:
			box = Vector4(minf(box.x, surf.x), minf(box.y, surf.z), maxf(box.z, surf.x), maxf(box.w, surf.z))
		used += 1
	for id in _state.keys():
		if not seen.has(id):
			_state.erase(id)
	for i in range(used, WADERS):
		_waders[i] = Vector4(0, -1e6, 0, 0)
	var on := used > 0 or n > 0
	if on:
		var reach := 0.25 + LIFE * SPREAD + 1.5   # (the furthest a swell spreads from the path, and its width)
		box += Vector4(-reach, -reach, reach, reach)
		for m in _mats:
			m.set_shader_parameter("ripple_box", box)
			m.set_shader_parameter("ripples_on", true)
			m.set_shader_parameter("ripple_clock", _clock)
			m.set_shader_parameter("waders", _waders)
			m.set_shader_parameter("wader_vel", _vels)
			m.set_shader_parameter("trail", _trail)
			m.set_shader_parameter("trail_n", n)
	elif _on:
		for m in _mats:
			m.set_shader_parameter("ripples_on", false)
	_on = on
