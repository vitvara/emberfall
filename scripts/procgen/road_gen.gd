class_name RoadGen
extends RefCounted
## Stage 3 (docs/PROCGEN.md): roads that follow the ground up and down. A* over the terrain grid with
## 16 neighbours (fewer zig-zags), a cost that grows with the square of the grade (steep hills get
## switchbacks by themselves), cheaper travel on roads already built (so lanes branch off them) and a
## price for crossing streams. Stretches steeper than MAX_GRADE are allowed at a high price: they
## become stairs. Paths are smoothed (Chaikin), given a smoothed height profile, then carved in.

const MAX_GRADE := 0.3       # steeper than this (~17°) is a stair
const STEEP_LIMIT := 0.8     # never steeper than this
const K_GRADE := 40.0
const STAIR_COST := 5.0
const REUSE := 0.35
const STREAM := 5.0
const NB := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	Vector2i(1, 2), Vector2i(2, 1), Vector2i(-1, 2), Vector2i(-2, 1),
	Vector2i(1, -2), Vector2i(2, -1), Vector2i(-1, -2), Vector2i(-2, -1)]

var t: TerrainGen
var nx: int
var nz: int
var sp: float
var net := PackedByteArray()        # 1 on cells the network runs through
var roads: Array = []               # {"pts": PackedVector2Array (1 m apart), "y": PackedFloat32Array,
									#  "hw": half width, "kind": String, "stair": PackedByteArray}
var edge_d := PackedFloat32Array()  # per cell: metres outside the nearest road's edge (< 0 on it)
var wiggle: FastNoiseLite = null    # optional cost field (0..1 × wiggle_k extra): long roads meander, never ruler-straight
var wiggle_k := 0.0
var block := PackedByteArray()      # optional: 1 on cells no path may enter (find() ignores it when empty)
var _hk := PackedFloat32Array()     # binary heap: keys...
var _hv := PackedInt32Array()       # ...and cells


func _init(terrain: TerrainGen) -> void:
	t = terrain
	nx = terrain.nx
	nz = terrain.nz
	sp = TerrainGen.SPACING
	net.resize(nx * nz)
	edge_d.resize(nx * nz)
	edge_d.fill(1e6)


func cell(p: Vector2) -> Vector2i:
	return Vector2i(clampi(roundi(p.x / sp), 1, nx - 2), clampi(roundi(p.y / sp), 1, nz - 2))


## Cells from a to b. With to_net it stops at the first network cell (b only steers the search).
func find(a: Vector2i, b: Vector2i, to_net: bool, win: Rect2i) -> PackedInt32Array:
	var hg := t.hgt
	var fl := t.flow
	var g := PackedFloat32Array()
	g.resize(nx * nz)
	g.fill(1e30)
	var came := PackedInt32Array()
	came.resize(nx * nz)
	came.fill(-1)
	var shut := PackedByteArray()
	shut.resize(nx * nz)
	_hk.clear()
	_hv.clear()
	var s := a.y * nx + a.x
	var goal := b.y * nx + b.x
	g[s] = 0.0
	_push(0.0, s)
	var found := -1
	var hw := REUSE if to_net else 1.0
	var blocks := block.size() == nx * nz
	while _hk.size() > 0:
		var i := _pop()
		if shut[i] == 1:
			continue
		shut[i] = 1
		if i == goal or (to_net and net[i] == 1):
			found = i
			break
		var ix := i % nx
		var iz := i / nx
		var hi: float = hg[i]
		for o: Vector2i in NB:
			var jx := ix + o.x
			var jz := iz + o.y
			if jx < win.position.x or jz < win.position.y or jx >= win.end.x or jz >= win.end.y:
				continue
			var j := jz * nx + jx
			if shut[j] == 1 or (blocks and block[j] == 1):
				continue
			var l := sp * Vector2(o).length()
			var grade := absf(hg[j] - hi) / l
			if grade > STEEP_LIMIT:
				continue
			var c := l * (1.0 + K_GRADE * grade * grade)
			if grade > MAX_GRADE:
				c *= STAIR_COST
			if fl[j] > 900.0:
				c += l * STREAM
			if wiggle != null:
				c *= 1.0 + wiggle_k * (wiggle.get_noise_2d(jx * sp, jz * sp) * 0.5 + 0.5)
			if net[j] == 1:
				c *= REUSE
			var ng := g[i] + c
			if ng < g[j]:
				g[j] = ng
				came[j] = i
				_push(ng + Vector2(jx - b.x, jz - b.y).length() * sp * hw, j)
	var out := PackedInt32Array()
	if found < 0:
		return out
	var k := found
	while k != -1:
		out.append(k)
		k = came[k]
	out.reverse()
	return out


## Add a found path to the network: smooth it, sample every metre, give it a smoothed height profile.
func add(cells: PackedInt32Array, hw: float, kind: String) -> void:
	if cells.size() < 2:
		return
	var raw := PackedVector2Array()
	for i in cells:
		net[i] = 1
		raw.append(Vector2(i % nx, i / nx) * sp)
	var pts := _resample(_chaikin(raw, 3), 1.0)
	var ys := profile(pts)
	var stair := _stairs(ys)
	roads.append({"pts": pts, "y": ys, "hw": hw, "kind": kind, "stair": stair})


## Give a road whose points were moved (e.g. squared up to a bridge) a fresh height profile.
func reprofile(r: Dictionary) -> void:
	r["y"] = profile(r["pts"])
	r["stair"] = _stairs(r["y"])


## A smoothed height profile along points: the bumps taken out, the climb kept.
func profile(pts: PackedVector2Array) -> PackedFloat32Array:
	var ys := PackedFloat32Array()
	for p in pts:
		ys.append(t.h(p.x, p.y))
	for _pass in 3:
		var sm := ys.duplicate()
		for k in range(1, ys.size() - 1):
			var acc := 0.0
			var cnt := 0
			for o in range(-4, 5):
				var q := clampi(k + o, 0, ys.size() - 1)
				acc += ys[q]
				cnt += 1
			sm[k] = acc / cnt
		ys = sm
	return ys


func _stairs(ys: PackedFloat32Array) -> PackedByteArray:
	var stair := PackedByteArray()
	stair.resize(ys.size())
	for k in range(1, ys.size() - 1):
		if absf(ys[k + 1] - ys[k - 1]) / 2.0 > MAX_GRADE * 0.8:
			stair[k] = 1
	return stair


## A paved round place (the village square): levelled to its mean height.
func add_place(c: Vector2, r: float) -> void:
	var acc := 0.0
	for k in 16:
		acc += t.h(c.x + cos(TAU * k / 16.0) * r * 0.7, c.y + sin(TAU * k / 16.0) * r * 0.7)
	roads.append({"pts": PackedVector2Array([c]), "y": PackedFloat32Array([acc / 16.0 + 0.2]), "hw": r,
		"kind": "square", "stair": PackedByteArray([0])})


## Cut and fill the terrain to the roads: level across the road, keep the grade along it, blend the
## verges back into the hillside.
func carve() -> void:
	var tgt := PackedFloat32Array()
	tgt.resize(nx * nz)
	for r in roads:
		var pts: PackedVector2Array = r["pts"]
		var ys: PackedFloat32Array = r["y"]
		var hw: float = r["hw"]
		var rc := int(ceilf((hw + 4.0) / sp))
		for k in pts.size():
			var c := cell(pts[k])
			for dz in range(-rc, rc + 1):
				for dx in range(-rc, rc + 1):
					var x := c.x + dx
					var z := c.y + dz
					if x < 0 or z < 0 or x >= nx or z >= nz:
						continue
					var i := z * nx + x
					var e := Vector2(x * sp, z * sp).distance_to(pts[k]) - hw
					if e < edge_d[i]:
						edge_d[i] = e
						tgt[i] = ys[k]
	var hg := t.hgt
	for i in nx * nz:
		var e := edge_d[i]
		if e < 4.0:
			hg[i] = lerpf(hg[i], tgt[i], 1.0 - smoothstep(0.3, 4.0, e))
	t.hgt = hg


## Metres outside the nearest road edge at p (bilinear over the grid; < 0 on a road).
func edge_at(p: Vector2) -> float:
	var fx := clampf(p.x / sp, 0.0, nx - 1.001)
	var fz := clampf(p.y / sp, 0.0, nz - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var u := fx - ix
	var v := fz - iz
	var i := iz * nx + ix
	return lerpf(lerpf(minf(edge_d[i], 50.0), minf(edge_d[i + 1], 50.0), u),
		lerpf(minf(edge_d[i + nx], 50.0), minf(edge_d[i + nx + 1], 50.0), u), v)


## Steepest non-stair grade on any road (a validator: should stay under MAX_GRADE).
func max_grade() -> float:
	var m := 0.0
	for r in roads:
		var ys: PackedFloat32Array = r["y"]
		var st: PackedByteArray = r["stair"]
		for k in range(1, ys.size() - 1):
			if st[k] == 0:
				m = maxf(m, absf(ys[k + 1] - ys[k - 1]) / 2.0)
	return m


static func _chaikin(p: PackedVector2Array, it: int) -> PackedVector2Array:
	for _k in it:
		var q := PackedVector2Array([p[0]])
		for i in p.size() - 1:
			q.append(p[i].lerp(p[i + 1], 0.25))
			q.append(p[i].lerp(p[i + 1], 0.75))
		q.append(p[p.size() - 1])
		p = q
	return p


static func _resample(p: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array([p[0]])
	var carry := 0.0
	for i in p.size() - 1:
		var a := p[i]
		var b := p[i + 1]
		var l := a.distance_to(b)
		var d := step - carry
		while d <= l:
			out.append(a.lerp(b, d / l))
			d += step
		carry = l - (d - step)
	if out[out.size() - 1].distance_to(p[p.size() - 1]) > 0.3:
		out.append(p[p.size() - 1])
	return out


func _push(k: float, v: int) -> void:
	_hk.append(k)
	_hv.append(v)
	var i := _hk.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if _hk[p] <= k:
			break
		_hk[i] = _hk[p]
		_hv[i] = _hv[p]
		i = p
	_hk[i] = k
	_hv[i] = v


func _pop() -> int:
	var top := _hv[0]
	var last := _hk.size() - 1
	var k := _hk[last]
	var v := _hv[last]
	_hk.resize(last)
	_hv.resize(last)
	if last == 0:
		return top
	var i := 0
	while true:
		var c := 2 * i + 1
		if c >= last:
			break
		if c + 1 < last and _hk[c + 1] < _hk[c]:
			c += 1
		if _hk[c] >= k:
			break
		_hk[i] = _hk[c]
		_hv[i] = _hv[c]
		i = c
	_hk[i] = k
	_hv[i] = v
	return top
