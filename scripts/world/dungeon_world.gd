class_name DungeonWorld
extends RaidWorld
## An instanced dungeon (docs/DUNGEONS.md §1–2): a party of 5 walks a chain of rooms and tunnels built from
## WorldData.DUNGEONS[<village>]["layout"], fights its monster packs and, at the bottom, the boss.
##   Packs pull together when a hero comes within their aggro range (or one of them is hit).
##   Wipe: after a few seconds everyone stands at the entrance again; packs already killed stay dead, the rest
##   reset (the boss goes back to sleep on his throne).
##   Win (the boss falls): boss loot (Loot.roll, dungeon-boss rank) and kill XP (HeroProgress), then a way out
##   opens behind the throne; walking into it (or back out through the entrance) emits exit_requested and main
##   puts the hero back at the cave mouth on the island.
## Same net_role idea as RaidWorld ("offline" now; "server"/"client" for the online finder, DG10).
## DG1 stand-ins: a procedural cavern round the layout (H11; cave kit art: DG3, layout: DG7), rats as packs and a scaled
## Rat Queen as the boss (DG8/DG9), the follow-the-leader bots below (real tunnel AI: DG2).

signal exit_requested(won: bool)

const TUNNEL_HW := 2.6        # (the map's fallback only: H11 tunnels are bent bands, 3.9–4.4 m half-width)
const UNIT_M := 0.5           # units keep this far inside the walls
const FOLLOW_GAP := 2.2       # followers walk this far apart along the leader's trail
const REGROUP_T := 8.0        # out of combat this long: fallen heroes get back up (stand-in until rests, DG2)
const WIPE_T := 4.0           # seconds between the last hero falling and the party standing at the entrance
const DOOR_R := 1.8           # walk this close to a door's curtain to go through
const ROCK := "Rock_Medium_%d"

var vid := ""
var d: Dictionary = {}
var dlevel := 1
var rooms: Array = []         # Rect2 on x/z
var tunnels: Array = []       # [Vector2 a, Vector2 b] room centre to room centre
var props: Array = []         # [Vector2 centre, radius]: solid things standing on the floor
var packs: Array = []         # {"mobs": Array, "aggro", "pulled", "dead", "boss"}
var route: Array = []         # Vector3: the entrance, each room's centre in order, the exit
var entrance := Vector3.ZERO  # where the party stands at the start and after a wipe
var door := Vector3.ZERO      # the entrance curtain (walking back into it leaves)
const BOSS_HP := 10000.0
var sweep_arm := {}           # the Rat King's tail arm while it sweeps: {pos, yaw} (bots jump when it nears them)
var exit_pos := Vector3.ZERO  # the way out behind the boss (open once he falls)
var exit_open := false
var cleared := false
var wipes := 0
var trail: Array = []         # the leader's footsteps (Vector3), newest last: followers walk them
var log_every := 0.0          # dev (--dgauto): print a status line this often (game seconds), 0 = off
var _log_t := 0.0
var _wipe_t := -1.0
var _calm_t := 0.0
var _door_armed := false
var _left := false
var _loot_rng := RandomNumberGenerator.new()
var _env_node: WorldEnvironment
var _base_env: Environment
var _hidden_lights: Array = []
var _rock_m: Material
var _floor_m: Material
var map: DungeonMap           # the round map in the corner (M: the whole warren)


## roster: [{"class", "peer" (0 = bot), "name"}] as RaidWorld.setup_roster; local_peer controls `player`.
func setup_dungeon(village: String, roster: Array, local_peer: int, autoplay: bool) -> void:
	vid = village
	d = WorldData.DUNGEONS.get(vid, {})
	if not d.has("layout"):
		push_error("dungeon: no layout for '%s'" % vid)
		return
	dlevel = int(d.get("level", 1))
	started = true
	countdown = 0.0
	_loot_rng.randomize()
	_read_layout()
	if visuals:
		_build_cave()
		_setup_env()
	_spawn_party(roster, local_peer, autoplay)
	_spawn_packs()
	if visuals and player != null:
		_hero_glow()
		map = DungeonMap.new()
		add_child(map)
		map.setup_dungeon(self)
	print("[dungeon] %s (%s): %d rooms, %d packs + %s, party %s" % [d["name"], vid, rooms.size(), packs.size() - 1,
		boss.unit_name, ", ".join(party_all().map(func(u): return "%s/%s L%d" % [u.unit_name, u.class_id, u.level]))])


static func _v2(a: Array) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))


static func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), 0.0, float(a[1]))


func _read_layout() -> void:
	var L: Dictionary = d["layout"]
	for r in L["rooms"]:
		var s := _v2(r["size"])
		rooms.append(Rect2(_v2(r["at"]) - s * 0.5, s))
	for t in L["tunnels"]:
		tunnels.append([(rooms[int(t[0])] as Rect2).get_center(), (rooms[int(t[1])] as Rect2).get_center()])
	entrance = _v3(L["entrance"])
	exit_pos = _v3(L["exit"])
	door = Vector3(entrance.x, 0.0, (rooms[0] as Rect2).end.y - 0.7)   # (the entrance room's +z wall)
	route = [entrance]
	for r in rooms:
		var c := (r as Rect2).get_center()
		route.append(Vector3(c.x, 0.0, c.y))
	route.append(exit_pos)
	var t0 := Time.get_ticks_msec()
	_shape_cave()
	print("[dungeon] cave shape: %dx%d field, outline %d points (%d ms)" % [_gn.x, _gn.y,
		outline.reduce(func(a, o): return a + (o as PackedVector2Array).size(), 0), Time.get_ticks_msec() - t0])


# ------------------------------------------------------------------ the cave's shape (H11)
# The floor is one organic outline, not boxes: every room is a rounded box with a couple of alcoves bulging out
# of its sides, every tunnel a bent, swelling band between two room centres, all blended with a smooth union
# (the joins flare like worn rock) and pushed in and out by noise. That signed distance (metres, < 0 on the
# floor) is sampled once into a grid: the walls, the floor mesh, the map's outline and every "is this floor"
# test (units, camera) read the same field, so what you see is what stops you.

const GRID := 0.5             # the distance field's cell (m)
const SMOOTH_K := 3.0         # smooth-union radius: how far the joins flare
const NOISE_AMP := 1.4        # the outline wanders this far in or out

var tpaths: Array = []        # PackedVector2Array: each tunnel's bent centre line (room centre to room centre)
var outline: Array = []       # PackedVector2Array loops: the floor's edge (field = 0), wall-building order
var _alcoves: Array = []      # [Vector2 centre, Vector2 half size]
var _tw: Array = []           # per tunnel: [base half-width, swell, phase]
var _tbox: Array = []         # per tunnel: Rect2 round its centre line, grown (the field skips it outside)
var _grid := PackedFloat32Array()
var _g0 := Vector2.ZERO
var _gn := Vector2i.ZERO
var _noise: FastNoiseLite


func _shape_cave() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(d["id"]) + "cave")
	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.seed = rng.randi()
	_noise.frequency = 0.06
	_noise.fractal_octaves = 3
	var dz := [Vector2(door.x, door.z), Vector2(exit_pos.x, exit_pos.z)]
	# Bent tunnels: a long lazy S off the straight line, swelling and narrowing along the way
	for t in tunnels:
		var a: Vector2 = t[0]
		var b: Vector2 = t[1]
		var nrm := (b - a).normalized().orthogonal()
		var amp := rng.randf_range(2.2, 4.0) * (1.0 if rng.randf() < 0.5 else -1.0)
		var amp2 := rng.randf_range(-1.4, 1.4)
		var path := PackedVector2Array()
		var n := maxi(8, ceili(a.distance_to(b) / 2.0))
		for k in n + 1:
			var s := float(k) / n
			path.append(a.lerp(b, s) + nrm * (amp * sin(PI * s) + amp2 * sin(TAU * s)))
		tpaths.append(path)
		var bx := Rect2(path[0], Vector2.ZERO)
		for p in path:
			bx = bx.expand(p)
		_tbox.append(bx.grow(14.0))
		_tw.append([rng.randf_range(3.9, 4.4), rng.randf_range(0.5, 0.9), rng.randf() * TAU])
	# Alcoves: 2–3 rounded bays off each room's sides (none at the doors)
	for r in rooms:
		var g := r as Rect2
		for k in rng.randi_range(2, 3):
			var side := rng.randi() % 4
			var u := rng.randf_range(0.2, 0.8)
			var p: Vector2 = [Vector2(g.position.x + g.size.x * u, g.position.y), Vector2(g.end.x, g.position.y + g.size.y * u),
				Vector2(g.position.x + g.size.x * u, g.end.y), Vector2(g.position.x, g.position.y + g.size.y * u)][side]
			if dz.any(func(z): return (z as Vector2).distance_to(p) < 9.0):
				continue
			var out: Vector2 = [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)][side]
			var hs := Vector2(rng.randf_range(2.2, 3.8), rng.randf_range(1.8, 3.0))
			if side % 2 == 1:
				hs = Vector2(hs.y, hs.x)
			_alcoves.append([p + out * rng.randf_range(0.5, 1.8), hs])
	# The field on its grid
	var fb := rooms[0] as Rect2
	for r in rooms:
		fb = fb.merge(r)
	for path in tpaths:
		for p in path:
			fb = fb.expand(p)
	for al in _alcoves:
		fb = fb.expand(al[0] + al[1]).expand(al[0] - al[1])
	fb = fb.grow(9.0)
	_g0 = fb.position
	_gn = Vector2i(ceili(fb.size.x / GRID) + 1, ceili(fb.size.y / GRID) + 1)
	_grid.resize(_gn.x * _gn.y)
	for iz in _gn.y:
		for ix in _gn.x:
			_grid[iz * _gn.x + ix] = _field(_g0 + Vector2(ix, iz) * GRID, dz)
	_trace_outline()


## The raw field at q (slow: the grid caches it; read _sd).
func _field(q: Vector2, dz: Array) -> float:
	var dmin := 1e9
	for r in rooms:
		var g := r as Rect2
		var hs := g.size * 0.5
		dmin = _smin(dmin, _round_box(q - g.get_center(), hs, minf(hs.x, hs.y) * 0.45), SMOOTH_K)
	for al in _alcoves:
		var hs: Vector2 = al[1]
		dmin = _smin(dmin, _round_box(q - al[0], hs, minf(hs.x, hs.y) * 0.8), SMOOTH_K * 0.7)
	for ti in tpaths.size():
		if not (_tbox[ti] as Rect2).has_point(q):
			continue   # (far from this tunnel: it can't change the field where it matters)
		var path: PackedVector2Array = tpaths[ti]
		var best := 1e9
		var bs := 0.0
		for k in path.size() - 1:
			var c := _seg_closest(q, path[k], path[k + 1])
			var dd := q.distance_to(c)
			if dd < best:
				best = dd
				bs = (k + path[k].distance_to(c) / maxf(path[k].distance_to(path[k + 1]), 0.001)) / (path.size() - 1)
		var w: Array = _tw[ti]
		dmin = _smin(dmin, best - (float(w[0]) + float(w[1]) * sin(bs * 9.0 + float(w[2]))), SMOOTH_K)
	# Noise: mostly pulls the walls in (lumps of rock), a little out; none at the two doors (their arches
	# stand against a true wall)
	var calm := 1.0
	for z in dz:
		calm = minf(calm, smoothstep(5.0, 11.0, q.distance_to(z)))
	return dmin + (_noise.get_noise_2d(q.x, q.y) * NOISE_AMP + 0.35) * calm


static func _round_box(p: Vector2, hs: Vector2, r: float) -> float:
	var q := Vector2(absf(p.x), absf(p.y)) - hs + Vector2(r, r)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r


static func _smin(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)


## The signed distance to the cave's edge at q (m, < 0 on the floor), from the grid.
func _sd(q: Vector2) -> float:
	var f := (q - _g0) / GRID
	var ix := floori(f.x)
	var iz := floori(f.y)
	if ix < 0 or iz < 0 or ix >= _gn.x - 1 or iz >= _gn.y - 1:
		return 9.0
	var fx := f.x - ix
	var fz := f.y - iz
	var i := iz * _gn.x + ix
	return lerpf(lerpf(_grid[i], _grid[i + 1], fx), lerpf(_grid[i + _gn.x], _grid[i + _gn.x + 1], fx), fz)


func _sd_grad(q: Vector2) -> Vector2:
	var h := GRID * 0.5
	return Vector2(_sd(q + Vector2(h, 0)) - _sd(q - Vector2(h, 0)), _sd(q + Vector2(0, h)) - _sd(q - Vector2(0, h))) / (2.0 * h)


## Marching squares over the grid: the floor's edge as closed loops, each turned so its outward normal n
## satisfies n · (−t.y, t.x) > 0 for the loop's tangent t (the wall builder relies on it), resampled ~1 m.
func _trace_outline() -> void:
	var nx := _gn.x
	var pts := {}     # edge key -> Vector2 crossing
	var adj := {}     # edge key -> [edge keys]
	var cross := func(k: int) -> Vector2:
		var ix := (k >> 1) % nx
		var iz := (k >> 1) / nx
		var a := iz * nx + ix
		var b := a + (1 if k & 1 == 0 else nx)
		var va: float = _grid[a]
		var vb: float = _grid[b]
		var t := clampf(va / (va - vb), 0.0, 1.0) if absf(va - vb) > 1e-6 else 0.5
		var pa := _g0 + Vector2(ix, iz) * GRID
		return pa + (Vector2(GRID, 0) if k & 1 == 0 else Vector2(0, GRID)) * t
	for iz in _gn.y - 1:
		for ix in nx - 1:
			var i := iz * nx + ix
			var c := (1 if _grid[i] < 0 else 0) | (2 if _grid[i + 1] < 0 else 0) | (4 if _grid[i + nx + 1] < 0 else 0) \
				| (8 if _grid[i + nx] < 0 else 0)
			if c == 0 or c == 15:
				continue
			var T := i * 2
			var B := (i + nx) * 2
			var Lk := i * 2 + 1
			var R := (i + 1) * 2 + 1
			var mid := (_grid[i] + _grid[i + 1] + _grid[i + nx] + _grid[i + nx + 1]) < 0.0
			var segs: Array
			match c:
				1, 14: segs = [[Lk, T]]
				2, 13: segs = [[T, R]]
				3, 12: segs = [[Lk, R]]
				4, 11: segs = [[R, B]]
				6, 9: segs = [[T, B]]
				7, 8: segs = [[Lk, B]]
				5: segs = [[T, R], [B, Lk]] if mid else [[Lk, T], [R, B]]
				10: segs = [[Lk, T], [R, B]] if mid else [[T, R], [B, Lk]]
			for sg in segs:
				for e in sg:
					if not pts.has(e):
						pts[e] = cross.call(e)
						adj[e] = []
				adj[sg[0]].append(sg[1])
				adj[sg[1]].append(sg[0])
	var seen := {}
	for start in adj.keys():
		if seen.has(start):
			continue
		var loop := PackedVector2Array()
		var prev := -1
		var cur: int = start
		while not seen.has(cur):
			seen[cur] = true
			loop.append(pts[cur])
			var nb: Array = adj[cur]
			var nxt: int = nb[0] if nb[0] != prev or nb.size() < 2 else nb[1]
			prev = cur
			cur = nxt
		if loop.size() < 12:
			continue   # (a speck)
		loop = _resample(loop, 1.0)
		var turn := 0.0
		for k in loop.size():
			var tg := loop[(k + 1) % loop.size()] - loop[k - 1]
			turn += _sd_grad(loop[k]).dot(Vector2(-tg.y, tg.x))
		if turn < 0.0:
			loop.reverse()
		outline.append(loop)


## A closed polyline smoothed a little and resampled every `step` metres.
static func _resample(loop: PackedVector2Array, step: float) -> PackedVector2Array:
	var sm := PackedVector2Array()
	var n := loop.size()
	for k in n:
		sm.append((loop[k - 1] + loop[k] * 2.0 + loop[(k + 1) % n]) * 0.25)
	var total := 0.0
	for k in n:
		total += sm[k].distance_to(sm[(k + 1) % n])
	var m := maxi(8, roundi(total / step))
	var seg := total / m
	var out := PackedVector2Array()
	var k := 0
	var acc := 0.0   # distance walked up to sm[k]
	for j in m:
		var want := j * seg
		while acc + sm[k].distance_to(sm[(k + 1) % n]) < want and k < n - 1:
			acc += sm[k].distance_to(sm[(k + 1) % n])
			k += 1
		var l := sm[k].distance_to(sm[(k + 1) % n])
		out.append(sm[k].lerp(sm[(k + 1) % n], clampf((want - acc) / maxf(l, 0.0001), 0.0, 1.0)))
	return out


# ------------------------------------------------------------------ walkable floor (solid walls)

func _inside(q: Vector2, m: float) -> bool:
	return _sd(q) < -m


static func _seg_closest(q: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	return a + ab * clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)


## The nearest floor point at least m inside the walls: down the field's slope.
func _nearest_inside(q: Vector2, m: float) -> Vector2:
	var p := q
	for k in 8:
		var s := _sd(p) + m
		if s <= 0.0:
			return p
		var g := _sd_grad(p)
		if g.length() < 0.05:
			break
		p -= g.normalized() * (s + 0.02)
	if _sd(p) < -m * 0.5:
		return p
	# (lost off the grid: back to the nearest point of the route)
	var best := Vector2(entrance.x, entrance.z)
	for r in route:
		var rp := Vector2((r as Vector3).x, (r as Vector3).z)
		if rp.distance_squared_to(q) < best.distance_squared_to(q):
			best = rp
	return best


## The point of a polyline nearest q: [point, distance along the line].
static func _poly_closest(q: Vector2, path: PackedVector2Array) -> Array:
	var best := INF
	var bp := path[0]
	var bs := 0.0
	var acc := 0.0
	for k in path.size() - 1:
		var c := _seg_closest(q, path[k], path[k + 1])
		if q.distance_squared_to(c) < best:
			best = q.distance_squared_to(c)
			bp = c
			bs = acc + path[k].distance_to(c)
		acc += path[k].distance_to(path[k + 1])
	return [bp, bs]


static func _poly_at(path: PackedVector2Array, s: float) -> Vector2:
	for k in path.size() - 1:
		var l := path[k].distance_to(path[k + 1])
		if s <= l:
			return path[k].lerp(path[k + 1], clampf(s / maxf(l, 0.0001), 0.0, 1.0))
		s -= l
	return path[-1]


func clamp_to_arena(p: Vector3) -> Vector3:
	var q := Vector2(p.x, p.z)
	for pr in props:
		var c: Vector2 = pr[0]
		var r: float = float(pr[1]) + 0.45
		if q.distance_to(c) < r:
			q = c + ((q - c).normalized() if q.distance_to(c) > 0.001 else Vector2.RIGHT) * r
	if not _inside(q, UNIT_M):
		q = _nearest_inside(q, UNIT_M)
	return Vector3(q.x, p.y, q.y)


## PlayerController: the camera stays on this side of the cave walls (fraction of the way a→b that is clear).
func camera_clip(a: Vector3, b: Vector3) -> float:
	var n := maxi(1, ceili(a.distance_to(b) / 0.25))
	for i in range(1, n + 1):
		var p := a.lerp(b, float(i) / n)
		if not _inside(Vector2(p.x, p.z), 0.9):
			return float(i - 1) / n
	return 1.0


# ------------------------------------------------------------------ the party and the monsters

## Everyone fights at the hero's level (a saved hero's, --level, else the dungeon's own).
func _party_level() -> int:
	if HeroProgress.active:
		return HeroProgress.level
	if HeroProgress.dev_level > 0:
		return clampi(HeroProgress.dev_level, 1, Progression.LEVEL_CAP)
	return dlevel


func _spawn_party(roster: Array, local_peer: int, autoplay: bool) -> void:
	var lvl := _party_level()
	for i in roster.size():
		var r: Dictionary = roster[i]
		var u := Unit.new()
		u.world = self
		var is_local: bool = int(r["peer"]) != 0 and int(r["peer"]) == local_peer
		u.is_player = is_local    # (before setup_class: the hero wears their own look and gear)
		u.setup_class(String(r["class"]), String(r["name"]))
		u.net_id = i
		u.owner_peer = int(r["peer"])
		u.level = lvl
		u._compute_stats()
		u.max_hp = u.max_hp_base
		u.hp = u.max_hp
		if u.resource_type == "mana":
			u.resource = u.max_resource
		u.position = _entrance_spot(i, roster.size())
		u.net_pos = u.position
		var side := -1.0 if i % 2 == 0 else 1.0
		u.set_meta("side", side)
		if is_local:
			player = u
		if net_role != "client" and (u.owner_peer == 0 or (is_local and autoplay)):
			var b := DungeonBot.new(u, self, side)
			b.lead = is_local
			u.brain = b
		_register(u)


## Two loose rows just inside the entrance, facing in.
func _entrance_spot(i: int, n: int) -> Vector3:
	var row := i % 2
	var col := float(i / 2) - float((n - 1) / 2) * 0.5
	return clamp_to_arena(entrance + Vector3(col * 2.2 + row * 1.1, 0.0, -row * 1.6))


func _spawn_packs() -> void:
	var L: Dictionary = d["layout"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(d["id"]))
	for pi in (L["packs"] as Array).size():
		var pk: Dictionary = L["packs"][pi]
		var c := _v2(pk["at"])
		var list: Array = []
		for e in pk["mobs"]:
			for k in int(e[1]):
				list.append(e)
		var mobs: Array = []
		for k in list.size():
			var e: Array = list[k]
			var a := TAU * k / list.size() + rng.randf_range(-0.3, 0.3)
			var p := c if list.size() == 1 else c + Vector2.from_angle(a) * rng.randf_range(1.6, 2.8)
			mobs.append(_spawn_mob(String(e[0]), String(e[2]) if e.size() > 2 else "", p, rng.randf() * TAU, pi, false))
		packs.append({"mobs": mobs, "aggro": float(pk.get("aggro", 8.0)), "pulled": false, "dead": false, "boss": false})
	var bd: Dictionary = L["boss"]
	boss = _spawn_mob(String(bd["mob"]), String(d.get("boss", "")), _v2(bd["at"]), PI, packs.size(), true)
	boss.is_boss = true
	boss.max_hp_base = BOSS_HP   # (rough tuning: ~110 s with a level-3 party, inside the 3 min soft enrage)
	boss.max_hp = BOSS_HP
	boss.hp = BOSS_HP
	boss.untargetable = true   # asleep on his throne until the party comes close
	packs.append({"mobs": [boss], "aggro": float(bd.get("aggro", 12.0)), "pulled": false, "dead": false, "boss": true})


## A monster from WorldData.MONSTERS at the dungeon's level (or its own, if higher); elites x2, the boss x3.
func _spawn_mob(id: String, nm: String, p: Vector2, yaw: float, group: int, is_boss: bool) -> Unit:
	var ros := WorldData.monster(id)
	var rank := String(ros.get("rank", "normal"))
	var lvl := maxi(int(ros.get("level_min", 1)), dlevel)
	var k := 3.0 if is_boss else (2.0 if rank != "normal" else 1.0)
	var u := Unit.new()
	u.world = self
	u.setup_mob(nm if nm != "" else String(ros.get("name", id)), 1000.0, 100.0, 2.0 if is_boss else (1.2 if k > 1.0 else 0.9),
		Models.make_monster(String(ros.get("model", "M1")), k, rank != "normal"), 2.6 * k, 1.7 * k,
		lvl, rank, String(ros.get("archetype", "balanced")))
	u.net_id = _next_id
	_next_id += 1
	u.position = clamp_to_arena(Vector3(p.x, 0.0, p.y))
	u.rotation.y = yaw
	u.net_pos = u.position
	_register(u)
	var br := MobBrain.new(u, self)   # (home = where it stands now)
	br.group = group
	br.aggro_radius = 0.0              # (the pack's aggro is the dungeon's: any hero, not just the player)
	br.leash = 80.0
	br.speed = 4.8 if is_boss else 5.6
	if id == "rat_king":
		br.tail_swap_every = 22.0
		br.swarm_every = 25.0
		br.plague_every = 9.0
	u.brain = br
	return u


# ------------------------------------------------------------------ queries (bots fight only what is pulled)

## The Rat King's "Rise, my children!": n giant rats out of the walls round him, already on the party.
func spawn_swarm(src: Unit, n: int) -> void:
	var gi := packs.size()
	var mobs: Array = []
	var prey: Unit = src.get_threat_target()
	if prey == null:
		prey = leader()
	for k in n:
		var a := TAU * (k + randf()) / n
		var at := Vector2(src.position.x, src.position.z) + Vector2.from_angle(a) * randf_range(5.0, 8.0)
		var r := _spawn_mob("giant_rat", "", at, a + PI, gi, false)
		r.in_combat = true
		r.add_threat(prey, 1.0)
		mobs.append(r)
	packs.append({"mobs": mobs, "aggro": 0.0, "pulled": true, "dead": false, "boss": false, "swarm": true})
	boss_emote("Rise, my children!")
	print("[king] swarm of %d rats (t=%.0fs)" % [n, fight_time])


func whelps_alive() -> Array:
	return units.filter(func(u): return u.team == "enemy" and u.alive and not u.is_boss and u.in_combat and not u.untargetable)


func boss_phase() -> int:
	return 1   # (no dragon flying in: the camera never leans toward the boss)


func boss_air_time() -> float:
	return 0.0


## The party walks behind this hero: the player while standing, else the tank.
func leader() -> Unit:
	if player != null and player.alive:
		return player
	return tank()


## A follower's place on the leader's trail: a few metres back per place in the line, a little to its side.
func follow_spot(u: Unit):
	var lead := leader()
	if lead == null or lead == u:
		return null
	var line := party_all().filter(func(p): return p != lead)
	var want := FOLLOW_GAP * (line.find(u) + 1)
	var acc := 0.0
	var prev := lead.flat_pos()
	var at := prev
	for i in range(trail.size() - 1, -1, -1):
		var p: Vector3 = trail[i]
		var seg := prev.distance_to(p)
		if acc + seg >= want:
			at = prev.lerp(p, (want - acc) / maxf(seg, 0.001))
			break
		acc += seg
		prev = p
		at = p
	var dir := lead.flat_pos() - at
	var side: float = u.get_meta("side", 1.0)
	if dir.length() > 0.1:
		at += Vector3(-dir.z, 0.0, dir.x).normalized() * side * 0.8
	return clamp_to_arena(at)


## Where a bot leading the party walks (dev --dgauto): toward the next living pack (then the way out once the
## boss is dead). Short of that pack's room it follows the centre line of the tunnel out of the room it is in
## (a carrot a few metres ahead), so it never walks into a wall corner.
func lead_goal(b) -> Variant:
	var u: Unit = b.unit
	var target := rooms.size() - 1
	var goal := exit_pos
	if not cleared:
		for pk in packs:
			if pk["dead"]:
				continue
			var m: Unit = (pk["mobs"] as Array).filter(func(x): return x.alive)[0]
			target = _room_of(m.flat_pos())
			goal = m.flat_pos()
			break
	var q := Vector2(u.position.x, u.position.z)
	var r := -1
	for i in rooms.size():
		if (rooms[i] as Rect2).has_point(q):
			r = i
			break
	if r < 0:   # in a tunnel: tunnel t joins rooms t and t + 1 (the layout is a chain)
		var best := INF
		for t in tpaths.size():
			var dd := q.distance_to(_poly_closest(q, tpaths[t])[0])
			if dd < best:
				best = dd
				r = t
	if r >= target or r >= tpaths.size():
		return goal
	var cs := _poly_closest(q, tpaths[r])   # (the tunnels bend: follow the bent centre line)
	var carrot := _poly_at(tpaths[r], float(cs[1]) + (4.0 if q.distance_to(cs[0]) < 1.5 else 0.5))
	return Vector3(carrot.x, 0.0, carrot.y)


func _room_of(p: Vector3) -> int:
	for i in rooms.size():
		if (rooms[i] as Rect2).has_point(Vector2(p.x, p.z)):
			return i
	return rooms.size() - 1


# ------------------------------------------------------------------ loop

func tick(delta: float) -> void:
	if net_role == "client":
		client_tick(delta)
		return
	_tick_packs()
	super.tick(delta)
	_tick_state(delta)


func start_combat() -> void:
	pass   # (combat follows the packs: _tick_state)


## A pack pulls together: a hero inside its aggro range, or one of it already fighting (hit by a stray spell).
func _tick_packs() -> void:
	for i in packs.size():
		var pk: Dictionary = packs[i]
		if pk["dead"]:
			continue
		var live: Array = (pk["mobs"] as Array).filter(func(m): return m.alive)
		if live.is_empty():
			pk["dead"] = true
			pk["pulled"] = false
			print("[dungeon] pack %d down (t=%.1f)" % [i, fight_time])
			continue
		if pk["pulled"]:
			if not live.any(func(m): return m.in_combat):   # (reset: home and whole again)
				pk["pulled"] = false
				if pk["boss"]:
					boss.untargetable = true
			continue
		for m in live:
			if m.in_combat or not (m as Unit).damage_by.is_empty():
				var t: Unit = (m as Unit).get_threat_target()
				_pull(i, t if t != null else leader())
				break
		if pk["pulled"]:
			continue
		for u in party_alive():
			if live.any(func(m): return (m as Unit).flat_pos().distance_to(u.flat_pos()) < float(pk["aggro"])):
				_pull(i, u)
				break


## MobBrain asks its world to pull its group.
func pull_group(group: int, target: Unit) -> void:
	if group >= 0 and group < packs.size():
		_pull(group, target)


func _pull(i: int, who: Unit) -> void:
	var pk: Dictionary = packs[i]
	if pk["pulled"] or who == null:
		return
	pk["pulled"] = true
	if pk["boss"]:
		boss.untargetable = false
		boss_emote("%s rises from his throne of bones!" % boss.unit_name)
	for m in pk["mobs"]:
		if m.alive:
			(m as Unit).add_threat(who, 1.0)
			m.in_combat = true
	print("[dungeon] pull pack %d (%d mobs) by %s" % [i, (pk["mobs"] as Array).filter(func(m): return m.alive).size(), who.unit_name])


func _tick_state(delta: float) -> void:
	if log_every > 0.0:
		_log_t += delta
		if _log_t >= log_every:
			_log_t = 0.0
			var lead := leader()
			print("[dungeon] status: leader %s at %s, combat %s, alive %d/5, packs left %d" % [lead.unit_name if lead else "-",
				lead.flat_pos().snapped(Vector3.ONE * 0.1) if lead else Vector3.ZERO, combat_active, party_alive().size(),
				packs.filter(func(p): return not p["dead"]).size()])
			if boss != null and boss.alive and boss.in_combat:
				print("[dungeon] boss %s hp %d/%d fight %.0fs" % [boss.unit_name, boss.hp, boss.max_hp, fight_time])
	var fighting := units.any(func(u): return u.team == "enemy" and u.alive and u.in_combat)
	if fighting and not combat_active:
		combat_active = true
		fight_time = 0.0
		_calm_t = 0.0
	elif not fighting and combat_active:
		combat_active = false
	# The wipe: everyone back at the entrance
	if _wipe_t >= 0.0:
		_wipe_t -= delta
		if _wipe_t < 0.0:
			_reset_after_wipe()
		return
	if not combat_active:
		_calm_t += delta
		if _calm_t > REGROUP_T:
			_calm_t = 0.0
			_regroup()
	# The leader's footsteps
	var lead := leader()
	if lead != null:
		if trail.is_empty() or (trail[-1] as Vector3).distance_to(lead.flat_pos()) > 1.0:
			trail.append(lead.flat_pos())
			if trail.size() > 120:
				trail.pop_front()
	# Doors: back out through the entrance (once the hero has stepped away from it), or out behind the throne
	if player != null and player.alive and not _left:
		var dd := player.flat_pos().distance_to(door)
		if dd > 4.5:
			_door_armed = true
		elif _door_armed and dd < DOOR_R:
			_leave(false)
		if exit_open and player.flat_pos().distance_to(exit_pos) < DOOR_R + 0.6:
			_leave(true)


func _check_end() -> void:
	if _wipe_t < 0.0 and not party_all().is_empty() and party_alive().is_empty():
		_wipe_t = WIPE_T
		wipes += 1
		_say("Your party has fallen… the warren drags you back to its mouth.", Color(1, 0.35, 0.3))
		print("[dungeon] wipe %d (t=%.1f)" % [wipes, fight_time])


func _reset_after_wipe() -> void:
	var party := party_all()
	for i in party.size():
		var u: Unit = party[i]
		_stand_up(u, 1.0)
		u.position = _entrance_spot(i, party.size())
		u.rotation.y = 0.0
		force_position(u)
	for pk in packs:
		if pk["dead"]:
			continue
		for m in pk["mobs"]:
			if m.alive:
				if pk.get("swarm", false):
					m.die()
				else:
					_reset_mob(m)
		pk["pulled"] = false
	boss.untargetable = true
	for h in hazards:
		h.queue_free()
	hazards.clear()
	for z in zones:
		z.queue_free()
	zones.clear()
	trail.clear()
	combat_active = false
	_door_armed = false
	_say("Back at the drain mouth. The packs you killed stay dead.", Color(1, 0.85, 0.5))
	print("[dungeon] reset after wipe %d: %d packs left" % [wipes, packs.filter(func(p): return not p["dead"]).size()])


## A hero back on their feet (after a wipe, or the regroup after a fight), healed to pct.
func _stand_up(u: Unit, pct: float) -> void:
	var was_dead := not u.alive
	u.alive = true
	u.auras.clear()
	u.casting = {}
	u.dash = {}
	u.target = null
	u.hp = u.max_hp * pct
	u.grounded = true
	u.vy = 0.0
	if u.resource_type == "mana":
		u.resource = maxf(u.resource, u.max_resource * pct)
	if was_dead:
		if u.nameplate:
			u.nameplate.modulate = u.color
		if u.model != null and u.model.has_method("play"):
			u.model.play("wake")


func _reset_mob(m: Unit) -> void:
	var br := m.brain as MobBrain
	m.threat.clear()
	m.damage_by.clear()
	m.target = null
	m.in_combat = false
	m.forced_target = null
	m.forced_target_time = 0.0
	m.auras.clear()
	m.casting = {}
	m.hp = m.max_hp
	if br != null:
		m.position = br.home
		m.rotation.y = br.home_yaw
		br._returning = false


## Quiet for a while after a fight: whoever fell gets back up beside the leader (stand-in for rests and the
## healer's resurrection, DG2).
func _regroup() -> void:
	var lead := leader()
	if lead == null:
		return
	for u in party_all():
		if not u.alive:
			_stand_up(u, 0.5)
			u.position = clamp_to_arena(lead.position + Vector3(randf_range(-2, 2), 0, randf_range(1, 3)))
			force_position(u)
			_say("%s gets back up." % u.unit_name, Color(1, 0.95, 0.6))


func _leave(won: bool) -> void:
	_left = true
	print("[dungeon] leaving %s (%s)" % [d.get("name", vid), "cleared" if won else "through the entrance"])
	exit_requested.emit(won)


# ------------------------------------------------------------------ kills, XP, loot

func on_unit_died(u: Unit) -> void:
	super.on_unit_died(u)
	if u.team != "enemy" or net_role == "client":
		return
	print("[dungeon] killed %s (level %d %s, t=%.1f)" % [u.unit_name, u.level, u.rank, fight_time])
	_grant_kill_xp(u)
	if u == boss:
		_victory()


## Offline: every kill of the party gives the hero XP by the monster's level and rank (as in the open world).
func _grant_kill_xp(u: Unit) -> void:
	if net_role != "offline" or not HeroProgress.active or player == null:
		return
	var rank := u.rank if Progression.RANK_XP.has(u.rank) else "normal"
	grant_xp(Progression.mob_xp(u.level, rank), "dungeon kill")


func grant_xp(n: float, source := "") -> void:
	pass   # (no XP any more: the hero levels by quests; the quest step is saved by _victory, the level comes when Hal pays)


## The boss is dead: his loot (dungeon-boss drop: 2 items of the village's gear tier) goes into the hero's bag,
## and the way out opens behind the throne.
func _victory() -> void:
	cleared = true
	boss_emote("%s is dead!" % boss.unit_name)
	for pk in packs:   # (his swarm dies with him)
		if pk.get("swarm", false):
			for m in pk["mobs"]:
				if m.alive:
					m.die()
	if net_role == "offline":
		QuestLog.record_saved_kill(String((d.get("layout", {}) as Dictionary).get("boss", {}).get("mob", "")))   # (the hub is gone: the story moves in the save)
	var at: String = Wardrobe.WEARS.get(player.class_id, [""])[0] if player != null else ""
	var items := Loot.roll(boss.level, "dungeon_boss", at, _loot_rng, vid.capitalize())
	var names: Array = []
	for it in items:
		names.append(String(Items.get_item(it).get("name", Items.base_of(it))))
	if net_role == "offline" and HeroProgress.active and not items.is_empty():
		var left := Wardrobe.take_into_bag(items)
		if not left.is_empty():
			_say("Bag full: %d item%s left behind." % [left.size(), "" if left.size() == 1 else "s"], Color(1, 0.5, 0.4))
	if not names.is_empty():
		_say("%s dropped: %s" % [boss.unit_name, ", ".join(names)], Color(0.95, 0.8, 0.45))
	print("[dungeon] loot: %s" % [items])
	exit_open = true
	if visuals:
		_door_arch(exit_pos + Vector3(0, 0, -0.5), 0.0, true)
	_say("A way out opens behind the throne.", Color(0.6, 1.0, 0.45))
	print("[dungeon] %s cleared (wipes %d), exit open at %s" % [d.get("name", vid), wipes, exit_pos])


# ------------------------------------------------------------------ the cave (stand-in rooms, DG3 replaces)

## H11: a natural cavern round the field's outline (DG3's cave kit art replaces it): one floor sheet that curls
## up into the walls' feet, one tall rock shell along every outline loop that bulges out, then leans in over
## the floor as overhangs and ceiling masses sinking into the dark (no lid), boulders half-sunk at the walls,
## wall torches with warm pools, the cistern's water.
const WALL_Y0 := 0.9          # the shell's first ring above its buried foot
const WALL_DY := 0.5          # ring spacing (m, before the per-spot height scale)
const WALL_RINGS := 26
const TORCH_EVERY := 15.0     # metres of wall between torches
const TORCH_Y := 2.7


func _build_cave() -> void:
	var cave := Node3D.new()
	cave.name = "Cave"
	add_child(cave)
	_rock_m = _cave_material()
	_floor_m = _rock_m
	var t0 := Time.get_ticks_msec()
	_build_floor(cave)
	_build_water(cave)
	var walls := _build_walls(cave)
	_build_boulders(cave, walls)
	_build_torches(cave, walls)
	_door_arch(door, PI, false)
	print("[dungeon] cave built in %d ms" % [Time.get_ticks_msec() - t0])


## The cave's one material (shaders/cave_rock.gdshader): Millbrook's biome rock ramp + crag texture for the
## walls, its soil ramp + soft mottle for the floor.
func _cave_material() -> ShaderMaterial:
	var mats := BuildingGen.materials("millbrook")
	var rock: ShaderMaterial = mats["rock"]
	var soil: ShaderMaterial = mats["soil"]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/cave_rock.gdshader")
	for i in 4:
		m.set_shader_parameter("r%d" % i, rock.get_shader_parameter("c%d" % i))
		m.set_shader_parameter("d%d" % i, soil.get_shader_parameter("c%d" % i))
	m.set_shader_parameter("rock_tone", rock.get_shader_parameter("tone_tex"))
	m.set_shader_parameter("rock_nrm", rock.get_shader_parameter("normal_tex"))
	m.set_shader_parameter("dirt_tone", soil.get_shader_parameter("tone_tex"))
	m.set_shader_parameter("dirt_nrm", soil.get_shader_parameter("normal_tex"))
	m.set_shader_parameter("r_lo", rock.get_shader_parameter("lo"))
	m.set_shader_parameter("r_hi", rock.get_shader_parameter("hi"))
	m.set_shader_parameter("d_lo", soil.get_shader_parameter("lo"))
	m.set_shader_parameter("d_hi", soil.get_shader_parameter("hi"))
	return m


## Floor height at field value s: gently uneven on the floor (never above 0: feet stay on it), then curling up
## into the wall's foot just past where units may stand.
func _floor_h(q: Vector2, s: float) -> float:
	var base := -0.07 + 0.06 * _noise.get_noise_2d(q.x * 3.1 + 40.0, q.y * 3.1)
	if s <= -0.45:
		return base
	return minf(base + 1.25 * pow(s + 0.45, 1.7), 3.4)


## One sheet over every grid cell near the floor (heights from the field), normals from its slope.
func _build_floor(cave: Node3D) -> void:
	var nx := _gn.x
	var hts := PackedFloat32Array()
	hts.resize(nx * _gn.y)
	var bump := PackedFloat32Array()   # (shading only: broad humps and hollows the feet never feel)
	bump.resize(nx * _gn.y)
	for iz in _gn.y:
		for ix in nx:
			var i := iz * nx + ix
			var q := _g0 + Vector2(ix, iz) * GRID
			hts[i] = _floor_h(q, _grid[i])
			bump[i] = hts[i] + 0.45 * _noise.get_noise_2d(q.x * 2.2 - 300.0, q.y * 2.2)
	var verts := PackedVector3Array()
	var nrms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var vid := {}
	for iz in _gn.y - 1:
		for ix in nx - 1:
			var i := iz * nx + ix
			if minf(minf(_grid[i], _grid[i + 1]), minf(_grid[i + nx], _grid[i + nx + 1])) > 4.6:
				continue
			var quad := [i, i + 1, i + nx + 1, i + nx]
			for c in quad:
				if not vid.has(c):
					vid[c] = verts.size()
					var cx: int = c % nx
					var cz: int = c / nx
					verts.append(Vector3(_g0.x + cx * GRID, hts[c], _g0.y + cz * GRID))
					var hx := bump[mini(c + 1, hts.size() - 1)] - bump[maxi(c - 1, 0)]
					var hz := bump[mini(c + nx, hts.size() - 1)] - bump[maxi(c - nx, 0)]
					nrms.append(Vector3(-hx, 2.0 * GRID, -hz).normalized())
					cols.append(Color(smoothstep(-0.2, -3.5, _grid[c]), 1, 1))   # (darker toward the walls)
			idx.append_array([vid[quad[0]], vid[quad[1]], vid[quad[2]], vid[quad[0]], vid[quad[2]], vid[quad[3]]])
	_add_chunked(cave, "Floor", verts, nrms, cols, idx, false)


## A big sheet cut into bands along z (CHUNK m) so the camera culls what's behind it; triangles go to the band
## of their first corner, each band with its own compact vertex arrays.
const CHUNK := 22.0


func _add_chunked(cave: Node3D, nm: String, verts: PackedVector3Array, nrms: PackedVector3Array, cols: PackedColorArray,
		idx: PackedInt32Array, shadows: bool) -> void:
	var bands := {}
	for t in range(0, idx.size(), 3):
		var b := floori(verts[idx[t]].z / CHUNK)
		if not bands.has(b):
			bands[b] = []   # (an Array: a PackedInt32Array in a Dictionary is copied, not appended to)
		(bands[b] as Array).append_array([idx[t], idx[t + 1], idx[t + 2]])
	for b in bands:
		var bi: Array = bands[b]
		var remap := {}
		var v := PackedVector3Array()
		var nr := PackedVector3Array()
		var co := PackedColorArray()
		var ix := PackedInt32Array()
		for i in bi:
			if not remap.has(i):
				remap[i] = v.size()
				v.append(verts[i])
				nr.append(nrms[i])
				if not cols.is_empty():
					co.append(cols[i])
			ix.append(remap[i])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = nr
		if not co.is_empty():
			arr[Mesh.ARRAY_COLOR] = co
		arr[Mesh.ARRAY_INDEX] = ix
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.name = "%s%d" % [nm, b]
		mi.mesh = mesh
		mi.material_override = _rock_m
		if not shadows:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cave.add_child(mi)


## The cistern's standing water: a sheet just over the floor, clear toward the room's edges (the floor's curl
## makes the shore at the walls, the fade the shore toward the tunnels).
func _build_water(cave: Node3D) -> void:
	var ci := -1
	for i in rooms.size():
		if String(d["layout"]["rooms"][i].get("id", "")) == "cistern":
			ci = i
	if ci < 0:
		return
	var g := rooms[ci] as Rect2
	var hs := g.size * 0.5
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var nx := _gn.x
	var vid := {}
	for iz in _gn.y - 1:
		for ix in nx - 1:
			var p := _g0 + Vector2(ix + 0.5, iz + 0.5) * GRID
			if _round_box(p - g.get_center(), hs, minf(hs.x, hs.y) * 0.45) > 0.5 or _sd(p) > 0.8:
				continue
			var quad := [Vector2i(ix, iz), Vector2i(ix + 1, iz), Vector2i(ix + 1, iz + 1), Vector2i(ix, iz + 1)]
			for c in quad:
				if not vid.has(c):
					vid[c] = verts.size()
					var q := _g0 + Vector2(c) * GRID
					verts.append(Vector3(q.x, 0.05, q.y))
					var rs := _round_box(q - g.get_center(), hs, minf(hs.x, hs.y) * 0.45)
					cols.append(Color(1, 1, 1, 1.0 - smoothstep(-4.0, 0.3, rs)))
			idx.append_array([vid[quad[0]], vid[quad[1]], vid[quad[2]], vid[quad[0]], vid[quad[2]], vid[quad[3]]])
	if idx.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.1, 0.17, 0.16, 0.55)
	water.vertex_color_use_as_albedo = true
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water.roughness = 0.06
	water.metallic = 0.15
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = mesh
	mi.material_override = water
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cave.add_child(mi)


## How far the open floor runs from the wall at p straight in (along −n) before the far side comes closer
## again: caps the overhang, so opposite walls meet over a tunnel and never cross far over a room.
func _clearance(p: Vector2, n: Vector2) -> float:
	var best := _sd(p)
	var x := 0.0
	while x < 30.0:
		x += 0.5
		var s := _sd(p - n * x)
		if s > best + 0.05:
			return x - 0.5
		best = minf(best, s)
	return 30.0


## The rock shell along every outline loop. Each spot of the wall gets its own overhang, bulge, height, strata
## phase and rib (slow noise along the loop); rock lumps on top (3D noise, none at the buried foot).
## Returns per loop the spots' [p, n, params] (torches and boulders sit on them).
func _build_walls(cave: Node3D) -> Array:
	var n3 := FastNoiseLite.new()
	n3.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n3.seed = _noise.seed + 7
	n3.frequency = 0.22
	n3.fractal_octaves = 2
	var out := []
	var verts := PackedVector3Array()
	var nrms := PackedVector3Array()
	var idx := PackedInt32Array()
	for loop in outline:
		var lp := loop as PackedVector2Array
		var n := lp.size()
		var raw := []
		for k in n:
			raw.append(_sd_grad(lp[k]).normalized())
		var spots := []
		for k in n:
			var nn := Vector2.ZERO
			for j in range(-3, 4):
				nn += raw[(k + j + n) % n]
			nn = nn.normalized()
			var q := lp[k]
			var a := _noise.get_noise_2d(q.x * 0.9 + 100.0, q.y * 0.9)    # slow along the wall
			var b := _noise.get_noise_2d(q.x * 2.3 - 50.0, q.y * 2.3)     # faster: ribs
			spots.append([q, nn, {
				"over": 0.75 + 0.55 * a, "bulge": 1.1 + 0.6 * b, "tall": 1.08 + 0.17 * _noise.get_noise_2d(q.x * 0.5, q.y * 0.5 + 77.0),
				"ph": a * 4.0, "rib": 0.45 * b, "cap": _clearance(q, nn) * 1.08}])
		out.append(spots)
		var base := verts.size()
		for k in n:
			var sp: Array = spots[k]
			for j in WALL_RINGS + 1:
				verts.append(_wall_point(sp, j, n3))
		var R := WALL_RINGS + 1
		for k in n:
			for j in R:
				var dpi := verts[base + ((k + 1) % n) * R + j] - verts[base + ((k - 1 + n) % n) * R + j]
				var dpj := verts[base + k * R + mini(j + 1, R - 1)] - verts[base + k * R + maxi(j - 1, 0)]
				nrms.append(dpj.cross(dpi).normalized())
		for k in n:
			var k2 := (k + 1) % n
			for j in WALL_RINGS:
				var A := base + k * R + j
				var B := base + k2 * R + j
				idx.append_array([A, B, B + 1, A, B + 1, A + 1])
	_add_chunked(cave, "Walls", verts, nrms, PackedColorArray(), idx, true)
	print("[dungeon] cave walls: %d spots, %d triangles" % [verts.size() / (WALL_RINGS + 1), idx.size() / 3])
	return out


## Height of ring j at a wall spot.
func _ring_y(sp: Array, j: int) -> float:
	if j == 0:
		return -0.35
	return WALL_Y0 + (j - 1) * WALL_DY * float(sp[2]["tall"])


## Ring j's point at a wall spot: out from the outline by the profile (buried foot, a bulge back into the rock
## up to ~4 m, strata ledges, then the overhang leaning in, capped by the clearance), plus rock lumps.
func _wall_point(sp: Array, j: int, n3: FastNoiseLite) -> Vector3:
	var p: Vector2 = sp[0]
	var n: Vector2 = sp[1]
	var pr: Dictionary = sp[2]
	var y := _ring_y(sp, j)
	var o := 0.5
	if j > 0:
		o = _wall_o(y, pr)
		o += 0.55 * n3.get_noise_3d(p.x, y * 0.8, p.y) * smoothstep(WALL_Y0, 2.6, y)
	return Vector3(p.x + n.x * o, y, p.y + n.y * o)


func _wall_o(y: float, pr: Dictionary) -> float:
	var o := 0.55 + float(pr["bulge"]) * smoothstep(WALL_Y0, 4.2, y)
	var cap: float = maxf(float(pr["cap"]), 1.0)
	var over := pow(maxf(y - 4.8, 0.0), 1.55) * 0.32 * float(pr["over"])
	o -= cap * tanh(over / cap)
	o += 0.32 * sin(y * 2.3 + float(pr["ph"])) * smoothstep(1.2, 2.6, y)
	o += float(pr["rib"]) * smoothstep(1.0, 3.0, y)
	return o


## Big boulders half-sunk at the walls' feet (solid: units walk round them).
func _build_boulders(cave: Node3D, walls: Array) -> void:
	if not ResourceLoader.exists(WorldRegion.NAT + (ROCK % 1) + ".gltf"):
		return
	var meshes: Array = []
	for i in 3:
		meshes.append(WorldRegion._nat_mesh(ROCK % (i + 1))[0])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(d["id"]) + "boulders")
	var xfs: Array = [[], [], []]
	var count := 0
	for spots in walls:
		var acc := TORCH_EVERY * 0.5
		var prev: Vector2 = (spots[0] as Array)[0]
		for sp in spots:
			var p: Vector2 = sp[0]
			var nrm: Vector2 = sp[1]
			acc += p.distance_to(prev)
			prev = p
			if acc < 11.0 or rng.randf() < 0.85:
				continue
			if door.distance_to(Vector3(p.x, 0, p.y)) < 8.0 or exit_pos.distance_to(Vector3(p.x, 0, p.y)) < 8.0:
				continue
			if float(sp[2]["cap"]) < 4.5:
				continue   # (not in the narrow tunnels)
			acc = 0.0
			for k in rng.randi_range(1, 2):
				var mi := rng.randi() % meshes.size()
				var aabb: AABB = (meshes[mi] as Mesh).get_aabb()
				var want := Vector3(rng.randf_range(3.0, 5.5), rng.randf_range(2.0, 3.8), rng.randf_range(2.6, 4.2)) * (1.0 if k == 0 else 0.6)
				var s := Vector3(want.x / maxf(aabb.size.x, 0.1), want.y / maxf(aabb.size.y, 0.1), want.z / maxf(aabb.size.z, 0.1))
				var yaw := atan2(nrm.x, nrm.y) + rng.randf_range(-0.5, 0.5)
				var basis := Basis.from_euler(Vector3(rng.randf_range(-0.15, 0.15), yaw, rng.randf_range(-0.15, 0.15))).scaled(s)
				var side := Vector2(-nrm.y, nrm.x) * (0.0 if k == 0 else rng.randf_range(-2.2, 2.2))
				var c2 := p + nrm * (0.7 if k == 0 else 0.1) + side
				var c := Vector3(c2.x, -0.55, c2.y)
				var centre := aabb.get_center()
				(xfs[mi] as Array).append(Transform3D(basis, c - basis * Vector3(centre.x, aabb.position.y, centre.z)))
				props.append([c2, minf(want.x, want.z) * 0.42])
				count += 1
	for i in meshes.size():
		AreaDress._multi(cave, meshes[i], _rock_m, xfs[i])
	print("[dungeon] cave: %d boulders" % count)


## Wall torches: an iron bracket driven into the rock, a big flame, a warm pool of light on wall and floor.
func _build_torches(cave: Node3D, walls: Array) -> void:
	var n3 := FastNoiseLite.new()   # (the same lumps as the wall: the bracket starts on its face)
	n3.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n3.seed = _noise.seed + 7
	n3.frequency = 0.22
	n3.fractal_octaves = 2
	var iron := Models.mat(Color(0.09, 0.08, 0.075), 0.3, 0.55)
	var count := 0
	for spots in walls:
		var acc := 0.0
		var prev: Vector2 = (spots[0] as Array)[0]
		for sp in spots:
			var p: Vector2 = sp[0]
			var nrm: Vector2 = sp[1]
			acc += p.distance_to(prev)
			prev = p
			if acc < TORCH_EVERY:
				continue
			if door.distance_to(Vector3(p.x, 0, p.y)) < 6.0 or exit_pos.distance_to(Vector3(p.x, 0, p.y)) < 6.0:
				continue
			acc = 0.0
			var o := _wall_o(TORCH_Y, sp[2]) + 0.55 * n3.get_noise_3d(p.x, TORCH_Y * 0.8, p.y)
			var face := Vector3(p.x + nrm.x * o, TORCH_Y, p.y + nrm.y * o)
			var inw := Vector3(-nrm.x, 0, -nrm.y)
			var holder := Node3D.new()
			holder.position = face
			cave.add_child(holder)
			holder.look_at(face + inw, Vector3.UP)   # (−z points out of the wall)
			Models.part(holder, Models.box(0.14, 0.14, 1.3), iron, Vector3(0, -0.05, 0.05), Vector3(-0.35, 0, 0))
			Models.part(holder, Models.box(0.5, 0.42, 0.1), iron, Vector3(0, -0.2, 0.0))
			Models.part(holder, Models.cyl(0.24, 0.13, 0.36), iron, Vector3(0, 0.12, -0.55))
			var tip := face + inw * 0.55 + Vector3(0, 0.32, 0)
			var fire := Vfx.emitter({"amount": 16, "lifetime": 0.7, "one_shot": false, "vmin": 0.7, "vmax": 1.3,
				"direction": Vector3.UP, "spread": 10.0, "box": Vector3(0.1, 0.05, 0.1), "size": 0.62,
				"shader": "flame_solid", "tall": 1.6, "colors": [Color(1, 0.88, 0.55, 1), Color(1, 0.5, 0.12, 0.95),
				Color(0.7, 0.15, 0.03, 0.55), Color(0.2, 0.05, 0.05, 0)]})
			fire.position = tip
			cave.add_child(fire)
			var l := OmniLight3D.new()
			l.position = tip + inw * 0.7 + Vector3(0, 0.3, 0)
			l.light_color = Color(1.0, 0.56, 0.24)
			l.omni_range = 14.0
			l.omni_attenuation = 1.2
			l.light_energy = 5.0
			cave.add_child(l)
			DungeonGate._flicker(l, 5.0, 0.5, 0.12 + 0.02 * (count % 5))
			count += 1
	print("[dungeon] cave: %d torches" % count)



## A rock-hewn doorway with the dungeon's green energy curtain (DungeonGate._vortex): the entrance (closed=false
## for the look only) and, once the boss falls, the way out. yaw: local +z points into the room. H11b: no square
## frame: a ragged arch of big rough rock chunks in the cave's own rock material (jambs of stacked, leaning,
## half-sunk blocks, a heavy keystone-and-lintel crown that bulges into the wall), so the opening looks cut
## out of the cavern instead of set into it. The jambs stay solid (circle colliders).
func _door_arch(at: Vector3, yaw: float, _exit: bool) -> void:
	var root := Node3D.new()
	root.name = "DoorArch"
	root.position = at + Basis(Vector3.UP, yaw) * Vector3(0, 0, 0.9)   # (the curtain where `at` is)
	root.rotation.y = yaw
	add_child(root)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(at) + 7
	var rock: Material = _rock_m if _rock_m != null else Models.mat(Color(0.2, 0.17, 0.14), 0.0, 1.0)
	var dark := Models.mat(Color(0.03, 0.028, 0.025), 0.0, 1.0)
	var hw := DungeonGate.MOUTH_W * 0.5
	var h := DungeonGate.MOUTH_H
	var z0 := DungeonGate.PORTAL_Z
	# jambs: four stacked blocks each, leaning in a little as they rise, each a different size and twist
	for sx in [-1.0, 1.0]:
		var y := -0.3
		for i in 4:
			var bh := rng.randf_range(1.2, 1.7)
			var bw := rng.randf_range(1.5, 2.1) - 0.15 * i
			var bd := rng.randf_range(1.9, 2.6)
			var cx: float = sx * (hw + bw * 0.5 - 0.25 - 0.12 * i + rng.randf_range(-0.12, 0.12))
			Models.part(root, Models.box(bw, bh, bd), rock, Vector3(cx, y + bh * 0.5, z0 + rng.randf_range(-0.15, 0.15)),
				Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(-0.25, 0.25), sx * rng.randf_range(0.0, 0.14)))
			y += bh * 0.85
		var pc: Vector3 = root.transform * Vector3(sx * (hw + 0.7), 0, z0)
		props.append([Vector2(pc.x, pc.z), 1.1])
	# the crown: blocks laid across the top, a heavy keystone in the middle sagging into the opening, lintel chunks
	# bridging jamb to keystone, all overlapping so no light shows between them
	var top := h - 0.15
	Models.part(root, Models.box(rng.randf_range(2.0, 2.4), 1.5, 2.4), rock, Vector3(0, top + 0.45, z0 + 0.05),
		Vector3(0.05, rng.randf_range(-0.12, 0.12), rng.randf_range(-0.06, 0.06)))
	for sx in [-1.0, 1.0]:
		Models.part(root, Models.box(rng.randf_range(2.2, 2.7), 1.3, 2.5), rock, Vector3(sx * (hw * 0.55 + 0.6), top + 0.35, z0),
			Vector3(rng.randf_range(-0.08, 0.08), rng.randf_range(-0.2, 0.2), -sx * rng.randf_range(0.1, 0.22)))
		Models.part(root, Models.box(rng.randf_range(1.5, 2.0), 1.2, 2.2), rock, Vector3(sx * (hw + 0.5), top - 0.3, z0 + 0.1),
			Vector3(0.0, rng.randf_range(-0.3, 0.3), -sx * rng.randf_range(0.05, 0.2)))
	# a few loose rocks heaped at the feet and a rubble shelf above, to break the straight lines
	for i in 7:
		var side := -1.0 if i % 2 == 0 else 1.0
		var s := rng.randf_range(0.35, 0.8)
		Models.part(root, Models.box(s * 1.3, s, s), rock,
			Vector3(side * (hw + rng.randf_range(0.2, 1.8)), s * 0.4 - 0.2, z0 + rng.randf_range(0.8, 1.7)),
			Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(0.0, 3.0), rng.randf_range(-0.4, 0.4)))
	Models.part(root, Models.box(DungeonGate.MOUTH_W + 0.4, h + 0.4, 0.3), dark, Vector3(0, h * 0.5, z0 - 0.7))
	DungeonGate._vortex(root)


## Gloom (H11): the arena's sky and sun go dark; a cool teal fill from high above (a far-off crack in the
## roof: soft shadows under the overhangs), teal-black fog matching the background so the walls' tops sink
## into it; the torches give the warm pools.
func _setup_env() -> void:
	for n in get_tree().root.find_children("*", "WorldEnvironment", true, false):
		_env_node = n
	if _env_node != null and _env_node.environment != null:
		_base_env = _env_node.environment
		var e: Environment = _base_env.duplicate()
		e.background_mode = Environment.BG_COLOR
		e.background_color = Color(0.012, 0.022, 0.026)
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color(0.34, 0.46, 0.5)
		e.ambient_light_energy = 0.8
		e.fog_enabled = true
		e.fog_light_color = Color(0.012, 0.022, 0.026)
		e.fog_density = 0.014
		e.fog_sky_affect = 0.0
		e.fog_height_density = 0.0
		e.volumetric_fog_albedo = Color(0.3, 0.38, 0.4)
		_env_node.environment = e
	for l in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		if not is_ancestor_of(l) and (l as DirectionalLight3D).visible:
			(l as DirectionalLight3D).visible = false
			_hidden_lights.append(l)
	var fill := DirectionalLight3D.new()
	fill.name = "CaveFill"
	fill.rotation = Vector3(-1.25, 0.5, 0.0)
	fill.light_color = Color(0.5, 0.78, 0.85)
	fill.light_energy = 0.35
	fill.shadow_enabled = false   # (shadows from the fill cost ~1 ms on the M1 for little: the floor darkens toward the walls instead)
	fill.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	fill.directional_shadow_max_distance = 32.0
	add_child(fill)


## A faint warm glow round the hero (a carried lamp's spill): the floor and the rats right round the party
## read between the torches.
func _hero_glow() -> void:
	var l := OmniLight3D.new()
	l.name = "HeroGlow"
	l.position = Vector3(0, 2.6, 0)
	l.light_color = Color(1.0, 0.78, 0.5)
	l.omni_range = 9.0
	l.omni_attenuation = 1.4
	l.light_energy = 1.1
	player.add_child(l)


func _exit_tree() -> void:
	if _env_node != null and is_instance_valid(_env_node) and _base_env != null:
		_env_node.environment = _base_env
	for l in _hidden_lights:
		if is_instance_valid(l):
			(l as DirectionalLight3D).visible = true


# ------------------------------------------------------------------ party bots (stand-in; DG2 replaces)

## A party bot in the dungeon: out of a fight it walks the leader's trail (the leading bot, --dgauto, walks room
## to room toward the next pack); in a fight it is BotBrain, fighting only what is pulled (whelps_alive) and
## standing round its target instead of round the raid's dragon.
class DungeonBot extends BotBrain:
	var lead := false
	var _walking := false

	func tick(delta: float) -> void:
		_delta = delta
		if not unit.alive or unit.is_dashing():
			return
		if not world.combat_active:
			if unit.target != null and (not unit.target.alive or unit.target.untargetable or not unit.target.in_combat):
				unit.target = null
			var moving := _travel(delta)
			if unit.role == GameData.ROLE_HEALER and not unit.is_casting():
				_act_healer(moving)
			return
		# Others give the tank a moment to grab the pack
		if unit.role != GameData.ROLE_TANK and world.tank() != null and world.fight_time < 1.0:
			return
		_choose_target()
		if _avoid(delta):
			_act(true)
			return
		_act(_position(delta))

	func _travel(delta: float) -> bool:
		var goal = world.lead_goal(self) if lead else world.follow_spot(unit)
		if goal == null:
			return false
		var dist := unit.flat_pos().distance_to(goal)
		if dist > (0.8 if lead else 1.8):
			_walking = true
		if _walking and dist < 0.6:
			_walking = false
		if not _walking:
			return false
		unit.move_toward_point(goal, delta, GameData.MOVE_SPEED)
		return true

	func _desired_slot():
		var t: Unit = unit.target
		match unit.role:
			GameData.ROLE_TANK:
				return null if t == null else _melee_spot_on(t)
			GameData.ROLE_MELEE:
				if t == null:
					return null
				if t.is_boss:
					return world.clamp_to_arena(t.flat_pos() + t.right() * side * (t.radius + 1.6))
				return _melee_spot_on(t)
			_:
				var anchor: Unit = t
				var tk: Unit = world.tank()
				if unit.role == GameData.ROLE_HEALER:
					anchor = tk
				elif anchor == null and tk != null:
					anchor = tk.target if tk.target != null else tk
				if anchor == null or anchor == unit:
					return null
				var far := 11.0 if unit.role == GameData.ROLE_RANGED else 8.0
				var away := unit.flat_pos() - anchor.flat_pos()
				if away.length() <= far + 4.0:
					return null
				return world.clamp_to_arena(anchor.flat_pos() + away.normalized() * far)
