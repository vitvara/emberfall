class_name BodyShape
extends RefCounted
## A hero's build, thin to heavy, for every skinned mesh of a CharModel: the body, its hair and brows, and
## every armour piece worn over it. Each mesh gets two blend shapes, "Heavy" and "Slim", from ONE fat field
## defined around the skeleton's bones (skeleton space, metres, rest T-pose), so the skin and whatever sits on
## it move by the same amount at the same place: belly, love handles, hips and seat, thighs, upper arms,
## calves and forearms, the neck, a double chin and full cheeks all grow together (and a boot or a pauldron
## grows with the leg or shoulder under it).
##
## The field at a point depends on WHERE the point is (height, which way it faces from the bone's axis, how
## far along the bone), not how far from the axis: a shell of armour 1 cm off the skin gets the same push as
## the skin under it. A vertex blends the fields of the bones it is skinned to by its skin weights; a bone the
## field doesn't know (the pauldron and belt-plate hinges) uses its nearest known parent.
##
## Shaped meshes are cached per (mesh, body): a hero only sets two blend shape values.
##   weight: -1 (slim) .. 0 (as made) .. +1 (heavy)

const HEAVY := "Heavy"
const SLIM := "Slim"
const SLIM_K := 0.4          # (thin: the heavy field reversed at this strength...)
const SLIM_MAX_R := 0.3      # (...and never more than this part of the way to the bone's axis)

static var _cache := {}      # "<mesh id>|<body key>" -> ArrayMesh with the two blend shapes
## The shaped body's skin, per body key: where each skin vertex is and how far it moves (skeleton space), on a
## grid, so whatever is worn over it (hair, beard, eyes, armour) moves with the skin right under it.
static var _skin := {}       # body key -> {"pos", "dh", "ds": Packed arrays, "grid": {Vector3i: PackedInt32Array}}
const CELL := 0.025
const ROOT := 0.008          # (a worn mesh's vertex this close to the skin is held on it: a "root")
const SPREAD_ITERS := 40     # (the free parts take their roots' move, spread over the mesh)


## Set a mesh instance's build (shaping its mesh the first time; weight 0 puts its own mesh back).
## is_body: the body itself (shaped by the field; shape it FIRST: everything else follows its skin).
static func apply(mi: MeshInstance3D, sk: Skeleton3D, weight: float, body_key: String, is_body := false) -> void:
	if mi == null or mi.mesh == null or mi.skin == null:
		return
	if not mi.has_meta("unshaped"):
		mi.set_meta("unshaped", mi.mesh)
	var own: Mesh = mi.get_meta("unshaped")
	if absf(weight) < 0.001:
		if mi.mesh != own:
			mi.mesh = own
		return
	var shaped := shaped_mesh(own, mi.skin, sk, body_key, is_body)
	if shaped == null:
		return
	if mi.mesh != shaped:
		mi.mesh = shaped
	var base := shaped.get_blend_shape_count() - 2     # (after the mesh's own shapes: the elves' "Size")
	mi.set_blend_shape_value(base, maxf(weight, 0.0))
	mi.set_blend_shape_value(base + 1, maxf(-weight, 0.0))


## A mesh instance whose mesh was swapped (a hooded hair): forget the old one so apply() shapes the new.
static func reset(mi: MeshInstance3D) -> void:
	if mi != null and mi.has_meta("unshaped"):
		mi.remove_meta("unshaped")


static func shaped_mesh(mesh: Mesh, skin: Skin, sk: Skeleton3D, body_key: String, is_body := false) -> ArrayMesh:
	var key := "%d|%s" % [mesh.get_instance_id(), body_key]
	if _cache.has(key):
		return _cache[key]
	var own: int = mesh.get_blend_shape_count()
	if own > 0 and (mesh as ArrayMesh).blend_shape_mode != Mesh.BLEND_SHAPE_MODE_NORMALIZED:
		return null     # (shapes of its own stored as offsets: not mixed with ours)
	# the moves: the body's from the field (fast); a worn mesh's from the files baked or cached before, else
	# worked out from the body's skin now (and kept in user:// for next time)
	var disp := {}
	var file := "" if is_body else _file_name(mesh, body_key)
	if file != "":
		disp = _load(file, mesh)
	if disp.is_empty():
		var t0 := Time.get_ticks_msec()
		disp = _displacements(mesh, skin, sk, body_key, is_body)
		if file != "":
			_save((bake_dir if bake_dir != "" else USER_DIR) + file, disp, mesh)
			if Time.get_ticks_msec() - t0 > 50:
				print("[shape] %s for %s: %d ms (kept)" % [mesh.resource_name, body_key, Time.get_ticks_msec() - t0])
	var out := ArrayMesh.new()
	out.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for i in own:
		out.add_blend_shape((mesh as ArrayMesh).get_blend_shape_name(i))
	out.add_blend_shape(HEAVY)
	out.add_blend_shape(SLIM)
	for s in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		for c in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			arrays[c] = null       # (the glTF's spare UV sets and colours: no material reads them)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var shapes: Array = (mesh as ArrayMesh).surface_get_blend_shape_arrays(s) if own > 0 else []
		for sh in shapes:
			for c in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
				if c < (sh as Array).size():
					sh[c] = null
		for d in [disp["h"][s], disp["s"][s]]:
			var moved := verts.duplicate()
			var dv: PackedVector3Array = d
			for v in moved.size():
				moved[v] += dv[v]
			var sa := []
			sa.resize(Mesh.ARRAY_MAX)
			sa[Mesh.ARRAY_VERTEX] = moved
			sa[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL]
			sa[Mesh.ARRAY_TANGENT] = arrays[Mesh.ARRAY_TANGENT]
			shapes.append(sa)
		var bones = arrays[Mesh.ARRAY_BONES]
		var per: int = (bones as PackedInt32Array).size() / maxi(verts.size(), 1) if bones != null else 4
		var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes, {}, flags)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
		if mesh is ArrayMesh:
			out.surface_set_name(out.get_surface_count() - 1, (mesh as ArrayMesh).surface_get_name(s))
	_cache[key] = out
	return out


# ------------------------------------------------------------------ baked / cached moves
# A worn mesh's moves take a while to work out (a helmet: seconds), and only depend on the mesh and the body:
# they are kept in small files, res://assets/chars/shape/ (baked for the game: scripts/visuals/dev/bake_shapes.gd)
# or user://shape/ (worked out on this machine). FIELD_VERSION goes up whenever the field changes.

const FIELD_VERSION := 4
const BAKE_DIR := "res://assets/chars/shape/"
const USER_DIR := "user://shape/"
static var bake_dir := ""     # (the bake tool: save here instead of user://)
static var written := {}      # (the bake tool: the files it wrote)


static func _file_name(mesh: Mesh, body_key: String) -> String:
	var src := mesh.resource_path
	if src == "":
		return ""
	return "%s_%s.bin" % [src.md5_text().substr(0, 16), body_key.to_lower()]


static func _load(file: String, mesh: Mesh) -> Dictionary:
	if bake_dir != "":
		return {}         # (baking: every mesh worked out afresh)
	for dir in [BAKE_DIR, USER_DIR]:
		var f := FileAccess.open_compressed(dir + file, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f == null:
			continue
		var d = f.get_var()
		f.close()
		if not (d is Dictionary) or int(d.get("v", 0)) != FIELD_VERSION:
			continue
		var h: Array = d.get("h", [])
		if h.size() != mesh.get_surface_count():
			continue
		var ok := true
		for s in h.size():
			ok = ok and (h[s] as PackedVector3Array).size() == mesh.surface_get_array_len(s)
		if ok and String(d.get("sig", "")) == _sig(mesh):
			return d
	return {}


## A mesh's fingerprint (its size and a sample of its vertices): a piece made again never takes old moves.
static func _sig(mesh: Mesh) -> String:
	var acc := Vector3.ZERO
	var n := 0
	for s in mesh.get_surface_count():
		var v: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		n += v.size()
		for i in range(0, v.size(), 61):
			acc += v[i] * float(i % 7 + 1)
	return "%d:%.4f:%.4f:%.4f" % [n, acc.x, acc.y, acc.z]


static func _save(path: String, disp: Dictionary, mesh: Mesh) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return
	var d := disp.duplicate()
	d["v"] = FIELD_VERSION
	d["sig"] = _sig(mesh)
	f.store_var(d)
	f.close()
	written[path.get_file()] = true


## {"h": [per surface: heavy moves], "s": [slim moves]}, in the mesh's own space. The body also leaves its
## skin (where each vertex is and how it moves) for the worn meshes to follow.
static func _displacements(mesh: Mesh, skin: Skin, sk: Skeleton3D, body_key: String, is_body: bool) -> Dictionary:
	var follow: Dictionary = {} if is_body else _skin.get(body_key, {})
	var skin_pos := PackedVector3Array()
	var skin_dh := PackedVector3Array()
	var skin_ds := PackedVector3Array()
	var skin_n := PackedVector3Array()
	var L := _landmarks(sk)
	if is_body:
		_face_landmarks(L, mesh, skin, sk)
	# skin bind -> field bone, and the mesh -> skeleton space transform (identity for the Quaternius parts)
	var bind_field := PackedStringArray()
	var to_sk := Transform3D.IDENTITY
	for i in skin.get_bind_count():
		var nm := String(skin.get_bind_name(i))
		var bi := sk.find_bone(nm) if nm != "" else skin.get_bind_bone(i)
		bind_field.append(_field_bone(sk, bi))
		if i == 0 and bi >= 0:
			to_sk = sk.get_bone_global_rest(bi) * skin.get_bind_pose(i)
	var back := to_sk.basis.inverse()
	var out := {"h": [], "s": []}
	for s in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
		var nrms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var n := verts.size()
		var pinned := PackedByteArray()
		pinned.resize(n)
		var has_roots := false
		var near := PackedInt32Array()
		near.resize(n)
		near.fill(-1)
		var per := bones.size() / maxi(n, 1)
		var hv := PackedVector3Array()
		var sv := PackedVector3Array()
		hv.resize(n)
		sv.resize(n)
		for v in n:
			var p := to_sk * verts[v]
			if not follow.is_empty():
				var f := _follow(follow, p)
				if not f.is_empty():
					hv[v] = f[0]
					sv[v] = f[1]
					near[v] = f[3]
					if float(f[2]) < ROOT:
						pinned[v] = 1
						has_roots = true
					continue
			var nv := (to_sk.basis * nrms[v]).normalized() if v < nrms.size() else Vector3.ZERO
			var dh := Vector3.ZERO
			var ds := Vector3.ZERO
			var wsum := 0.0
			for k in per:
				var w := weights[v * per + k]
				if w <= 0.0:
					continue
				var b := bones[v * per + k]
				var fb := bind_field[b] if b < bind_field.size() else "root"
				var d := _field(p, nv, fb, L)
				dh += d[0] * w
				ds += d[1] * w
				wsum += w
			if wsum > 0.0:
				dh /= wsum
				ds /= wsum
			hv[v] = dh
			sv[v] = ds
			if is_body:
				skin_pos.append(p)
				skin_dh.append(dh)
				skin_ds.append(ds)
				skin_n.append(nv)
		if has_roots:
			var spread := _spread(verts, arrays[Mesh.ARRAY_INDEX], pinned, [hv, sv])
			hv = spread[0]
			sv = spread[1]
		if not follow.is_empty():
			# never into the skin: a vertex that sat outside the skin keeps (most of) its height over the skin
			# under it (a beard over a grown wattle, a pad over a fuller shoulder)
			hv = _clear(hv, follow["dh"], follow, near, verts, to_sk)
			sv = _clear(sv, follow["ds"], follow, near, verts, to_sk)
		for v in n:                 # (skeleton space -> the mesh's own)
			hv[v] = back * hv[v]
			sv[v] = back * sv[v]
		out["h"].append(hv)
		out["s"].append(sv)
	if is_body:     # (a body made of several meshes, an outfit's torso, arms, legs, feet and head: one skin)
		var S: Dictionary = _skin.get(body_key, {"pos": PackedVector3Array(), "dh": PackedVector3Array(),
			"ds": PackedVector3Array(), "n": PackedVector3Array(), "grid": {}})
		var base: int = (S["pos"] as PackedVector3Array).size()
		S["pos"] = (S["pos"] as PackedVector3Array) + skin_pos
		S["dh"] = (S["dh"] as PackedVector3Array) + skin_dh
		S["ds"] = (S["ds"] as PackedVector3Array) + skin_ds
		S["n"] = (S["n"] as PackedVector3Array) + skin_n
		var grid: Dictionary = S["grid"]
		for i in skin_pos.size():
			var c := Vector3i((skin_pos[i] / CELL).floor())
			if not grid.has(c):
				grid[c] = PackedInt32Array()
			grid[c].append(base + i)
		_skin[body_key] = S
	return out


static func _clear(dv: PackedVector3Array, sd: PackedVector3Array, S: Dictionary, near: PackedInt32Array,
		verts: PackedVector3Array, to_sk: Transform3D) -> PackedVector3Array:
	var fp: PackedVector3Array = S["pos"]
	var fn: PackedVector3Array = S["n"]
	for v in dv.size():
		var i := near[v]
		if i < 0:
			continue
		var q := to_sk * verts[v]
		var h0 := (q - fp[i]).dot(fn[i])
		if h0 <= 0.0005:
			continue
		var h1 := (q + dv[v] - fp[i] - sd[i]).dot(fn[i])
		var want := maxf(h0, 0.001)
		if h1 < want:
			dv[v] += fn[i] * (want - h1)
	return dv


## How the skin nearest to p moves: [heavy, slim] (an inverse-distance blend of the skin vertices within a
## little of the nearest one), or [] when no skin is near (then the field itself is used).
static func _follow(S: Dictionary, p: Vector3) -> Array:
	var grid: Dictionary = S["grid"]
	var pos: PackedVector3Array = S["pos"]
	var c := Vector3i((p / CELL).floor())
	for reach in [1, 2, 4]:
		var cand := PackedInt32Array()
		var best := 1e9
		var best_i := -1
		for x in range(-reach, reach + 1):
			for y in range(-reach, reach + 1):
				for z in range(-reach, reach + 1):
					var k := c + Vector3i(x, y, z)
					if grid.has(k):
						for i in grid[k]:
							cand.append(i)
							var dd := p.distance_squared_to(pos[i])
							if dd < best:
								best = dd
								best_i = i
		if cand.is_empty() or sqrt(best) > reach * CELL:
			continue
		var lim := sqrt(best) + 0.012          # (the nearest skin and its close neighbours: smooth across vertices)
		lim *= lim
		var dh := Vector3.ZERO
		var ds := Vector3.ZERO
		var ws := 0.0
		for i in cand:
			var d2 := p.distance_squared_to(pos[i])
			if d2 <= lim:
				var w := 1.0 / (d2 + 0.00002)
				dh += (S["dh"][i] as Vector3) * w
				ds += (S["ds"][i] as Vector3) * w
				ws += w
		return [dh / ws, ds / ws, sqrt(best), best_i]
	return []


## A worn mesh moves as one piece: its roots (held on the skin) keep the skin's move, every other vertex
## takes a smooth blend of its neighbours' (repeated: the roots' moves spread out over the free parts), so a
## beard's tip, a boot's cuff or the ends of long hair keep their shape instead of each copying the skin
## nearest to it. Vertices split along UV seams are welded first (no cracks).
static func _spread(verts: PackedVector3Array, idx, pinned: PackedByteArray, fields: Array) -> Array:
	var n := verts.size()
	var uid := PackedInt32Array()
	uid.resize(n)
	var ids := {}
	for v in n:
		var k := Vector3i((verts[v] * 20000.0).round())
		if not ids.has(k):
			ids[k] = ids.size()
		uid[v] = ids[k]
	var m := ids.size()
	var fixed := PackedByteArray()
	fixed.resize(m)
	var cnt := PackedInt32Array()
	cnt.resize(m)
	var nb: Array = []
	nb.resize(m)
	for u in m:
		nb[u] = PackedInt32Array()
	var tri: PackedInt32Array = idx if idx != null else PackedInt32Array(range(n))
	for t in range(0, tri.size() - 2, 3):
		for e in 3:
			var a := uid[tri[t + e]]
			var b := uid[tri[t + (e + 1) % 3]]
			if a != b and not (nb[a] as PackedInt32Array).has(b):
				nb[a].append(b)
				nb[b].append(a)
	for v in n:
		if pinned[v]:
			fixed[uid[v]] = 1
	var out := []
	for f in fields:
		var arr: PackedVector3Array = (f as PackedVector3Array).duplicate()
		var cur := PackedVector3Array()
		cur.resize(m)
		cnt.fill(0)
		for v in n:
			cur[uid[v]] += arr[v]
			cnt[uid[v]] += 1
		for u in m:
			cur[u] /= maxf(cnt[u], 1)
		for it in SPREAD_ITERS:
			var nxt := cur.duplicate()
			for u in m:
				if fixed[u]:
					continue
				var nbs: PackedInt32Array = nb[u]
				if nbs.is_empty():
					continue
				var acc := Vector3.ZERO
				for j in nbs:
					acc += cur[j]
				nxt[u] = acc / nbs.size()
			cur = nxt
		for v in n:
			arr[v] = cur[uid[v]]
		out.append(arr)
	return out


# ------------------------------------------------------------------ the field

const _KNOWN := ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head",
	"clavicle_l", "upperarm_l", "lowerarm_l", "hand_l", "thigh_l", "calf_l", "foot_l", "ball_l",
	"clavicle_r", "upperarm_r", "lowerarm_r", "hand_r", "thigh_r", "calf_r", "foot_r", "ball_r"]
## A limb bone's field runs from its head to its child's head.
const _CHILD := {"clavicle": "upperarm", "upperarm": "lowerarm", "lowerarm": "hand", "thigh": "calf",
	"calf": "foot", "foot": "ball", "ball": "ball_leaf"}


## The bone whose field a skinned bone uses: itself, a finger's hand, a hinge bone's nearest known parent.
static func _field_bone(sk: Skeleton3D, bi: int) -> String:
	while bi >= 0:
		var nm := sk.get_bone_name(bi)
		if nm in _KNOWN:
			return nm
		bi = sk.get_bone_parent(bi)
	return "root"


## Where the body's parts are (from this body's own skeleton: man, woman, elf).
## The chin and throat of this body's own face (from the body mesh, centre line): the wattle grows from them.
##   chin_z: the chin's most forward point; chin_y: the underside of the chin; neck_z: the throat's front.
static func _face_landmarks(L: Dictionary, mesh: Mesh, skin: Skin, sk: Skeleton3D) -> void:
	var hd: float = L["head"]
	var to_sk := Transform3D.IDENTITY
	if skin.get_bind_count() > 0:
		var bi := sk.find_bone(String(skin.get_bind_name(0)))
		if bi >= 0:
			to_sk = sk.get_bone_global_rest(bi) * skin.get_bind_pose(0)
	var pts := PackedVector3Array()
	for s in mesh.get_surface_count():
		for v in (mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			var q := to_sk * v
			if absf(q.x) < 0.012 and q.y > hd - 0.1 and q.y < hd + 0.04:
				pts.append(q)
	var chin_z := -9.0
	var neck_z := -9.0
	for q in pts:
		if q.y > hd - 0.05:
			chin_z = maxf(chin_z, q.z)
		elif q.y < hd - 0.065:
			neck_z = maxf(neck_z, q.z)
	if chin_z < -1.0 or neck_z < -1.0:
		return
	var chin_y := hd
	for q in pts:
		if q.z > (chin_z + neck_z) * 0.5 and q.y < chin_y:
			chin_y = q.y
	L["chin_z"] = chin_z
	L["chin_y"] = chin_y
	L["neck_z"] = neck_z


static func _landmarks(sk: Skeleton3D) -> Dictionary:
	var key := "L%d" % sk.get_instance_id()
	var pos := {}
	for nm in _KNOWN + ["ball_leaf_l", "ball_leaf_r", "root"]:
		var bi := sk.find_bone(nm)
		pos[nm] = sk.get_bone_global_rest(bi).origin if bi >= 0 else Vector3.ZERO
	var L := {"pos": pos}
	L["hip"] = float(pos["pelvis"].y)
	L["neck"] = float(pos["neck_01"].y)
	L["head"] = float(pos["Head"].y)
	L["spine"] = [pos["pelvis"], pos["spine_01"], pos["spine_02"], pos["spine_03"], pos["neck_01"], pos["Head"]]
	# hand ends a little past the wrist, the head's axis straight up from the Head bone
	for s in ["l", "r"]:
		var h: Vector3 = pos["hand_" + s]
		pos["handend_" + s] = h + (h - pos["lowerarm_" + s]).normalized() * 0.09
	return L


static func _bump(x: float, c: float, w: float) -> float:
	var t := (x - c) / w
	return exp(-t * t)


## The spine's axis (x = 0) at a height: z between the spine bones.
static func _spine_z(L: Dictionary, y: float) -> float:
	var ch: Array = L["spine"]
	if y <= (ch[0] as Vector3).y:
		return (ch[0] as Vector3).z
	for i in ch.size() - 1:
		var a: Vector3 = ch[i]
		var b: Vector3 = ch[i + 1]
		if y <= b.y:
			return lerpf(a.z, b.z, (y - a.y) / maxf(b.y - a.y, 0.001))
	return (ch[ch.size() - 1] as Vector3).z + 0.01


## [heavy displacement, slim displacement] at p for a vertex skinned to bone fb.
static func _field(p: Vector3, nv: Vector3, fb: String, L: Dictionary) -> Array:
	if fb in ["pelvis", "spine_01", "spine_02", "spine_03", "root"]:
		return _torso(p, L)
	if fb in ["neck_01", "Head"]:
		return _head(p, nv, L)
	var side := fb.substr(fb.length() - 1)
	var kind := fb.substr(0, fb.length() - 2)
	var pos: Dictionary = L["pos"]
	var a: Vector3 = pos[fb]
	var b: Vector3
	if kind == "hand":
		b = pos["handend_" + side]
	else:
		b = pos[String(_CHILD[kind]) + "_" + side]
	var ab := b - a
	var len2 := maxf(ab.length_squared(), 0.0001)
	var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	var rv := p - (a + ab * t)
	var r := rv.length()
	if r < 0.0005:
		return [Vector3.ZERO, Vector3.ZERO]
	var n := rv / r
	var amp := 0.0
	match kind:
		"thigh":
			# full at the hip, less at the knee; the inner thigh less (the thighs would meet), the seat more
			var inner := maxf(n.x * (-1.0 if side == "l" else 1.0), 0.0)
			amp = lerpf(0.052, 0.03, t) * (1.0 - 0.5 * inner)
			amp += 0.03 * maxf(-n.z, 0.0) * clampf(1.0 - t / 0.35, 0.0, 1.0)     # (the seat)
			amp += 0.012 * maxf(n.x * (1.0 if side == "l" else -1.0), 0.0) * clampf(1.0 - t / 0.5, 0.0, 1.0)  # (hips)
		"calf":
			amp = lerpf(0.03, 0.012, smoothstep(0.0, 1.0, t)) + 0.008 * maxf(-n.z, 0.0) * _bump(t, 0.3, 0.3)
		"foot":
			amp = 0.009 * (1.0 - 0.6 * t)
			if n.y < 0.0:
				amp *= 1.0 + n.y    # (not the sole)
		"ball":
			amp = 0.004 * maxf(n.y, 0.0)
		"clavicle":
			amp = 0.018 + 0.008 * maxf(n.y, 0.0)
		"upperarm":
			# the upper arm fills out, most underneath (hanging when the arm is down)
			amp = lerpf(0.03, 0.02, t) + 0.018 * maxf(-n.y, 0.0) * _bump(t, 0.45, 0.4)
		"lowerarm":
			amp = lerpf(0.02, 0.008, smoothstep(0.0, 1.0, t))
		"hand":
			amp = lerpf(0.006, 0.002, t)
	var dh := n * amp
	var ds := -n * minf(amp * SLIM_K, r * SLIM_MAX_R)
	return [dh, ds]


## The trunk: one axis up the spine, the push by height and by the way the skin faces (belly in front,
## love handles at the sides, the back), so all the spine bones share it (no steps between them).
static func _torso(p: Vector3, L: Dictionary) -> Array:
	var hip: float = L["hip"]
	var nk: float = L["neck"]
	var a := (p.y - hip) / maxf(nk - hip, 0.1)          # 0 at the pelvis, 1 at the neck
	var rv := Vector3(p.x, 0.0, p.z - _spine_z(L, p.y))
	var r := rv.length()
	if r < 0.0005:
		return [Vector3.ZERO, Vector3.ZERO]
	var n := rv / r
	var below := clampf(1.0 + a / 0.35, 0.0, 1.0)      # (fades out below the hips, into the legs)
	var top := 1.0 - smoothstep(0.78, 1.05, a) * 0.7   # (the shoulders and the base of the neck: less)
	var front := 0.088 * _bump(a, 0.24, 0.24) + 0.04 * _bump(a, 0.6, 0.12) + 0.03 * _bump(a, -0.05, 0.12)
	var sides := 0.055 * _bump(a, 0.12, 0.2) + 0.03 * _bump(a, 0.5, 0.25)
	var backs := 0.024 + 0.04 * _bump(a, -0.12, 0.13) + 0.01 * _bump(a, 0.75, 0.2)
	var fz := maxf(n.z, 0.0)
	var bz := maxf(-n.z, 0.0)
	var amp := (front * fz * fz + backs * bz * bz + sides * n.x * n.x) * below * top
	var dh := n * amp + Vector3(0, -0.18 * amp * fz * fz, 0)   # (a heavy belly hangs a little)
	# slim: a flat belly and a narrow waist, ribs and hips stay
	var slim := (0.035 * _bump(a, 0.22, 0.22) * fz * fz + 0.02 * _bump(a, 0.18, 0.22) * n.x * n.x + 0.008 * bz * bz) * below
	var ds := -n * minf(slim, r * SLIM_MAX_R)
	return [dh, ds]


## The wattle: the soft part between the chin and the throat filled out to a round pouch. A centre sits in the
## throat a little under the chin; everything nearer to it than a rounded (ellipsoid) pouch is pushed straight
## out from it onto the pouch, softly (no crease where the pouch ends). The pouch reaches forward to just
## short of the chin's tip and hangs below the chin, so the chin keeps its point and the neck grows a bulge.
static func _wattle(p: Vector3, L: Dictionary) -> Vector3:
	if not L.has("chin_z"):
		return Vector3.ZERO
	var cz: float = L["chin_z"]
	var nz: float = L["neck_z"]
	var cyb: float = L["chin_y"]
	var o := Vector3(0.0, cyb - 0.004, nz - 0.012)                 # (in the throat, under the chin)
	var rad := Vector3(0.058, 0.05, (cz - o.z) * 0.86)            # (sideways, down, forward)
	var d := p - o
	if d.z < -0.01 or d.y > 0.03:
		return Vector3.ZERO                                       # (behind the throat, above the chin's underside)
	var q := Vector3(d.x / rad.x, minf(d.y, 0.0) / rad.y, maxf(d.z, 0.0) / rad.z)
	var e := q.length()
	if e >= 1.15 or e < 0.001:
		return Vector3.ZERO
	# out to the pouch: e -> ~1, smoothly (a soft max of e and 1), and less up at the chin's own level
	var soft := log(exp(e * 9.0) + exp(9.0)) / 9.0                # (≈ max(e, 1), no corner)
	var k := (soft - e) / e
	var up := 1.0 - smoothstep(0.0, 0.03, d.y)                     # (fades out above the chin's underside)
	return d * k * up


## The neck and the face: a thicker neck, a soft double chin, full cheeks; nothing from the eyes up (the eyes,
## brows, nose bridge and scalp stay as made). The chin itself never moves forward: the fat goes UNDER the
## jaw (surfaces facing down are pushed down) and into the throat (pushed forward), so the line from the
## chin to the neck turns into one round curve instead of a point.
## nv: the surface's normal there (skeleton space; only the under-jaw fill uses it).
static func _head(p: Vector3, nv: Vector3, L: Dictionary) -> Array:
	var hd: float = L["head"]
	var hy := p.y - hd                                   # 0 at the Head bone; the chin's underside is ~2 cm below
	var cz := _spine_z(L, p.y) + 0.012
	var rv := Vector3(p.x, 0.0, p.z - cz)
	var r := rv.length()
	if r < 0.0005:
		return [Vector3.ZERO, Vector3.ZERO]
	var n := rv / r
	var fz := maxf(n.z, 0.0)
	var lat := absf(n.x)
	var chin_y: float = L.get("chin_y", hd - 0.022)
	var cy := p.y - chin_y                               # 0 at the chin's underside
	var side := smoothstep(-0.35, 0.35, n.z)              # (the face's half, not the back of the head)
	var neck := 0.028 * (1.0 - smoothstep(-0.02, 0.012, cy))   # a thick neck all round, up to the jaw
	# a full face: round cheeks from the jaw up to under the eyes, heavy jowls, a little at the temples
	var cheek := 0.026 * _bump(hy, 0.045, 0.04) * pow(lat, 0.5) * side
	var apple := 0.009 * _bump(hy, 0.062, 0.018) * smoothstep(0.35, 0.8, lat) * smoothstep(0.2, 0.7, n.z)
	var jowl := 0.017 * _bump(cy, 0.022, 0.024) * pow(lat, 0.8) * side
	var temple := 0.005 * _bump(hy, 0.12, 0.04) * pow(lat, 2.0)
	var nape := 0.016 * _bump(hy, -0.01, 0.045) * maxf(-n.z, 0.0)
	var dh := n * (neck + cheek + apple + jowl + temple + nape) + _wattle(p, L)
	var ds := -n * minf(0.3 * neck + 0.35 * cheek + 0.3 * jowl, r * SLIM_MAX_R)   # (lean: hollow cheeks, a slim neck)
	return [dh, ds]
