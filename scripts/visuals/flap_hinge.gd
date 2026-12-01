class_name FlapHinge
extends SkeletonModifier3D
## The belt's front and back plates (art/models/belt.py) hang from under the band on bone chains
## flap_f_0 .. flap_f_2 (and flap_b_*; the first a child of the pelvis, its head the hinge; *_end marks the
## foot). Each plate is metal: one rigid piece hinged along its top edge on the band (it swings forward and
## back only, its whole top stays on the belt; the user, 2026-11-30: a bending chain kinked ("broken"), a
## one-point hinge let the top lift off). Every frame, after the clips: the plate hangs (as worn, leaning a
## little toward straight down); the legs push it at three contact points across it (right, middle, left: the
## user's call) at every point down it, each kept as far from each thigh and shin as it was in the rest pose;
## the swing is eased, quick out of a leg's way, slower back (stiff, no flicker). The first bone takes it.

const CHAINS := ["flap_f", "flap_b"]
const NSEG := 3
const EASE_OUT := 0.7           # (per 1/60 s: the share of the way to a pushed-out swing: quick, the leg
                                # never passes through)
const EASE_BACK := 0.3          # (back toward the hang: stiff, no swinging about (the user, 2026-11-30: "not
                                # too floppy, more rigid"; "still too loose"))
const HANG := 0.15              # (the plate's hang leaning this much toward straight down)
const CLEAR := {"flap_f": 0.75, "flap_b": 0.9}   # (of each contact point's rest distance from each leg bone:
                                # the front plate is pushed less: the user, 2026-11-30, "less movement")
const MAX_OUT := {"flap_f": 0.45, "flap_b": 0.9}  # (radians out from as worn, at most)

var _ids := {}
var _st := {}                   # chain -> {x: world points, xp: their last positions, clear: [[per leg bone]]}
var _hw := {}                   # chain -> each point's half-width (metres): the legs are tested at its edges


## The chains' bones, if missing (fit_rest() puts them where the worn belt was bound). Add them before
## binding any mesh skinned to them.
static func add_bones(sk: Skeleton3D) -> void:
	for c in CHAINS:
		var par := sk.find_bone("pelvis")
		for k in NSEG + 1:
			var nm := "%s_%s" % [c, str(k) if k < NSEG else "end"]
			var b := sk.find_bone(nm)
			if b < 0:
				b = sk.add_bone(nm)
				sk.set_bone_parent(b, par)
				sk.set_bone_rest(b, Transform3D.IDENTITY)
				sk.set_bone_pose(b, Transform3D.IDENTITY)
			par = b


## The chains' rests from a belt mesh's skin: exactly where the exporter bound it.
static func fit_rest(sk: Skeleton3D, skin: Skin) -> void:
	if skin == null:
		return
	var glob := {}
	for i in skin.get_bind_count():
		var nm := String(skin.get_bind_name(i))
		if nm.begins_with("flap_"):
			glob[nm] = skin.get_bind_pose(i).affine_inverse()
	for c in CHAINS:
		var par_g := sk.get_bone_global_rest(sk.find_bone("pelvis"))
		for k in NSEG + 1:
			var nm := "%s_%s" % [c, str(k) if k < NSEG else "end"]
			var b := sk.find_bone(nm)
			if b < 0 or not glob.has(nm):
				break
			var local: Transform3D = par_g.affine_inverse() * glob[nm]
			sk.set_bone_rest(b, local)
			sk.set_bone_pose(b, local)
			par_g = glob[nm]


## Start the plates afresh (a new belt, a teleport).
func reset() -> void:
	_st.clear()
	_hw.clear()


## Each chain point's half-width, read off the belt mesh (its vertices are in skeleton space at rest): the
## widest the plate reaches sideways among the vertices that ride that point's bone (the foot: the last bone's
## lower half).
func fit_widths(sk: Skeleton3D, mesh: Mesh, skin: Skin) -> void:
	_hw.clear()
	if mesh == null or skin == null:
		return
	var bind_name := {}
	for i in skin.get_bind_count():
		bind_name[i] = String(skin.get_bind_name(i))
	var side := Vector3(1, 0, 0)
	for c in CHAINS:
		var w := []
		for k in NSEG + 1:
			w.append(0.0)
		_hw[c] = w
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var Bn = arr[Mesh.ARRAY_BONES]
		var Wt = arr[Mesh.ARRAY_WEIGHTS]
		if Bn == null or Wt == null:
			continue
		var per := int(Bn.size() / max(V.size(), 1))
		for vi in V.size():
			var best := -1
			var bw := 0.0
			for q in per:
				if Wt[vi * per + q] > bw:
					bw = Wt[vi * per + q]
					best = Bn[vi * per + q]
			var nm := String(bind_name.get(best, ""))
			if not nm.begins_with("flap_"):
				continue
			var parts := nm.rsplit("_", true, 1)
			var c := parts[0]
			if not _hw.has(c):
				continue
			var k := int(parts[1])
			var x := absf(V[vi].dot(side))
			_hw[c][k] = maxf(_hw[c][k], x)
			if k == NSEG - 1:
				var foot := sk.get_bone_global_rest(sk.find_bone(c + "_end")).origin
				if V[vi].distance_to(foot) < 0.08:
					_hw[c][NSEG] = maxf(_hw[c][NSEG], x)
	for c in _hw:                   # (point k sits between bone k-1 and bone k: the narrower)
		var w: Array = _hw[c]
		var out := [0.0]
		for k in range(1, NSEG + 1):
			out.append(0.85 * (minf(w[k - 1], w[k]) if k < NSEG else w[NSEG] if w[NSEG] > 0.0 else w[NSEG - 1]))
		_hw[c] = out


## The angle about `axis` from u to v (both seen in the plane square to it).
static func _signed(u: Vector3, v: Vector3, axis: Vector3) -> float:
	var a := (u - axis * u.dot(axis))
	var b := (v - axis * v.dot(axis))
	return atan2(axis.dot(a.cross(b)), a.dot(b))


static func _closest(a: Vector3, b: Vector3, p: Vector3) -> Vector3:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-8), 0.0, 1.0)
	return a + ab * t


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if _ids.is_empty():
		for nm in ["pelvis", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r"]:
			_ids[nm] = sk.find_bone(nm)
		for c in CHAINS:
			for k in NSEG + 1:
				var nm := "%s_%s" % [c, str(k) if k < NSEG else "end"]
				_ids[nm] = sk.find_bone(nm)
		if _ids.values().has(-1):
			_ids.clear()
			return
	var xf := sk.global_transform
	var inv := xf.affine_inverse()
	var f60 := clampf(delta, 0.001, 0.05) * 60.0
	var pel_g := sk.get_bone_global_pose(_ids["pelvis"])
	var down := (inv.basis * Vector3.DOWN).normalized()
	var turn := pel_g.basis.orthonormalized() * sk.get_bone_global_rest(_ids["pelvis"]).basis.orthonormalized().inverse()
	var side0 := Vector3(1, 0, 0)
	var side := (turn * side0).normalized()
	var segs := []                  # (the legs now: thigh and shin per side)
	var segs0 := []                 # (and at rest)
	for s in ["l", "r"]:
		var j := [_ids["thigh_" + s], _ids["calf_" + s], _ids["foot_" + s]]
		for q in 2:
			segs.append([sk.get_bone_global_pose(j[q]).origin, sk.get_bone_global_pose(j[q + 1]).origin])
			segs0.append([sk.get_bone_global_rest(j[q]).origin, sk.get_bone_global_rest(j[q + 1]).origin])
	for c in CHAINS:
		var ids := []
		for k in NSEG:
			ids.append(_ids["%s_%d" % [c, k]])
		var end: int = _ids[c + "_end"]
		var hw: Array = _hw.get(c, [0.0, 0.0, 0.0, 0.0])
		# the plate as bound, under the pelvis: its hinge, its points down the middle (S), its foot
		var G0 := pel_g * sk.get_bone_rest(ids[0])
		var H := G0.origin
		var S := [H]
		var G := G0
		for k in range(1, NSEG):
			G = G * sk.get_bone_rest(ids[k])
			S.append(G.origin)
		S.append((G * sk.get_bone_rest(end)).origin)
		var foot0: Vector3 = S[NSEG] - H
		var flen := foot0.length()
		# its hang: turned toward straight down
		var hang := foot0.normalized().slerp(down, HANG).normalized() * flen
		var st: Dictionary = _st.get(c, {})
		if st.is_empty():
			var clear := []             # (the contact points at rest: per point down, per spot across, per leg bone)
			var pts := []
			for k in NSEG:
				pts.append(sk.get_bone_global_rest(ids[k]).origin)
			pts.append(sk.get_bone_global_rest(end).origin)
			for k in NSEG + 1:
				var spots := []
				for e in [0.0, -1.0, 1.0]:
					var pt: Vector3 = pts[k] + side0 * (e * hw[k])
					var row := []
					for sg in segs0:
						row.append(CLEAR[c] * (pt - _closest(sg[0], sg[1], pt)).length())
					spots.append(row)
				clear.append(spots)
			st = {"clear": clear, "th": _signed(foot0, hang, side)}
		var clear: Array = st["clear"]
		# the plate hinges along its top edge (the band): it only swings about the sideways axis, its whole top
		# stays on the belt. Its hang, then the legs push it at three spots across (right, middle, left) at
		# every point down it
		var th := _signed(foot0, hang, side)
		for it in 4:
			var moved := false
			for k in range(1, NSEG + 1):
				for e in 3:
					var rel: Vector3 = (S[k] as Vector3) - H + side * ([0.0, -1.0, 1.0][e] * hw[k])
					var pt: Vector3 = H + Quaternion(side, th) * rel
					for j in segs.size():
						var q := _closest(segs[j][0], segs[j][1], pt)
						var dq: Vector3 = pt - q
						var cl: float = clear[k][e][j]
						if dq.length() >= cl or cl <= 0.0 or dq.length() < 1e-5:
							continue
						var d := _signed(pt - H, q + dq.normalized() * cl - H, side)
						if absf(d) > 1e-5:
							th += d
							pt = H + Quaternion(side, th) * rel
							moved = true
			if not moved:
				break
		# eased (no flicker as the legs come and go): quick out of a leg's way, slower back
		var prev: float = st["th"]
		var out := absf(th - _signed(foot0, hang, side)) > absf(prev - _signed(foot0, hang, side))
		th = lerpf(prev, th, 1.0 - pow(1.0 - (EASE_OUT if out else EASE_BACK), f60))
		# never back past as worn (into the body: "prevent it sinking into the character"), never too far out
		var hv := H - pel_g.origin
		hv -= down * hv.dot(down)
		var osg := signf(_signed(foot0, foot0 + hv.normalized() * 0.1, side))   # (the sign of "outward")
		th = clampf(th * osg, 0.0, MAX_OUT[c]) * osg
		st["th"] = th
		_st[c] = st
		var Q := Quaternion(side, th)
		# the first bone takes the turn; the rest stay as bound
		var nb := Basis(Q) * G0.basis
		sk.set_bone_pose_rotation(ids[0], (pel_g.basis.inverse() * nb).get_rotation_quaternion())
		sk.set_bone_pose_position(ids[0], sk.get_bone_rest(ids[0]).origin)
		for k in range(1, NSEG):
			sk.set_bone_pose_rotation(ids[k], sk.get_bone_rest(ids[k]).basis.get_rotation_quaternion())
			sk.set_bone_pose_position(ids[k], sk.get_bone_rest(ids[k]).origin)
