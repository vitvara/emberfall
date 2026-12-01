class_name PadHinge
extends SkeletonModifier3D
## Shoulder pads (art/models/pauldrons.py) ride a helper bone per side, pauldron_l/r: a child of the clavicle
## whose head is a hinge on top of the shoulder. Every frame, after the clips (and HeroIK, which must come
## before this in the skeleton's children), the pad turns by part of the upper arm's swing away from the
## arms-down idle pose the pad was modelled in: K_IDLE of it while the arm hangs or swings at the side,
## rising to K_UP as the arm lifts overhead, plus a small lift. So the pad rises with an overhead strike but
## never swings into the head (as a pad fixed on the upper arm would), and the arm never punches through it
## (as through one fixed on the clavicle).

const K_IDLE := 0.2
const K_UP := 0.45
const IDLE_DROP := 1.187        # (68 degrees: the game's idle arm below the T-pose; pauldrons.py IDLE_DROP)
const LIFT := 0.025             # (metres up and out at full lift)
const SIDES := ["l", "r"]

var _bones := {}                # side -> [pad, clavicle, upperarm, lowerarm]


## The helper bones, if missing: under the clavicles, at the upper arms' rest (fit_rest() then puts them where
## the worn pad's mesh was bound). Add them before binding any mesh skinned to them.
static func add_bones(sk: Skeleton3D) -> void:
	for s in SIDES:
		if sk.find_bone("pauldron_" + s) >= 0:
			continue
		var b := sk.add_bone("pauldron_" + s)
		sk.set_bone_parent(b, sk.find_bone("clavicle_" + s))
		var r := sk.get_bone_rest(sk.find_bone("upperarm_" + s))
		sk.set_bone_rest(b, r)
		sk.set_bone_pose(b, r)


## The pad bones' rests from a pad mesh's skin: exactly where the exporter bound it (each bind pose is the
## inverse of its bone's rest in skeleton space).
static func fit_rest(sk: Skeleton3D, skin: Skin) -> void:
	if skin == null:
		return
	for i in skin.get_bind_count():
		var nm := String(skin.get_bind_name(i))
		if not nm.begins_with("pauldron_"):
			continue
		var b := sk.find_bone(nm)
		if b < 0:
			continue
		var par := sk.get_bone_global_rest(sk.get_bone_parent(b))
		var local := par.affine_inverse() * skin.get_bind_pose(i).affine_inverse()
		sk.set_bone_rest(b, local)
		sk.set_bone_pose(b, local)


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if _bones.is_empty():
		for s in SIDES:
			var ids := [sk.find_bone("pauldron_" + s), sk.find_bone("clavicle_" + s), sk.find_bone("upperarm_" + s),
				sk.find_bone("lowerarm_" + s)]
			if not ids.has(-1):
				_bones[s] = ids
	for s in _bones:
		var ids: Array = _bones[s]
		var pad: int = ids[0]
		var elbow := sk.get_bone_rest(ids[3]).origin                  # (the elbow in the upper arm's frame)
		var d_rest := (sk.get_bone_rest(ids[2]).basis * elbow).normalized()   # (clavicle frame from here on)
		var up := (sk.get_bone_global_rest(ids[1]).basis.inverse() * Vector3.UP).normalized()
		var flat := (d_rest - up * d_rest.dot(up)).normalized()
		var d_idle := (flat * cos(IDLE_DROP) - up * sin(IDLE_DROP)).normalized()
		var d := (sk.get_bone_pose_rotation(ids[2]) * elbow).normalized()
		# how far the arm is raised: 0 hanging (or swinging at the side) .. 1 overhead
		var f := smoothstep(deg_to_rad(140.0), deg_to_rad(30.0), acos(clampf(d.dot(up), -1.0, 1.0)))
		var swing := Quaternion.IDENTITY
		if d.dot(d_idle) > -0.995:
			swing = Quaternion(d_idle, d)
		var q := Quaternion.IDENTITY.slerp(swing, lerpf(K_IDLE, K_UP, f))
		var rest := sk.get_bone_rest(pad)
		sk.set_bone_pose_rotation(pad, q * rest.basis.get_rotation_quaternion())
		sk.set_bone_pose_position(pad, rest.origin + (up + flat * 0.4) * (LIFT * f))
