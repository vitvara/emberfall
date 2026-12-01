class_name AnimLod
extends RefCounted
## Animation level of detail for rigs (dragons, whelps, townsfolk, raiders): how often a rig at a spot
## should update its pose. On screen and near: every frame. Further out: every 2nd, then every 4th frame
## (the skipped time is handed over in one step, so clips keep their speed). Off screen or beyond FREEZE:
## not at all (only the time piles up, capped, for when it comes back into view).
## Measured (Millbrook, --benchcpu): eight far-off whelp/beast DragonRigs rebuilt their wing membranes every
## frame for 4.8 ms; the townsfolk's AnimationTrees cost 1.5 ms.
##
##   var dt := AnimLod.tick(self, delta, radius)   # 0.0 = skip this frame, else the time to advance by

const MID := 22.0      # metres: beyond this, every 2nd frame
const FAR := 45.0      # beyond this, every 4th frame
const FREEZE := 110.0  # beyond this, no updates
const MAX_STEP := 0.25 # (a long-paused rig catches up by at most this much)

static var _frame := -1
static var _cam: Camera3D
static var _cam_pos := Vector3.ZERO
static var _planes: Array[Plane] = []


## Per frame for one rig: how much time to advance it by (0.0 = skip). `radius`: how far the rig reaches
## from its origin (a dragon's wings), so it isn't paused while a wingtip is still on screen.
static func tick(n: Node3D, delta: float, radius := 2.0) -> float:
	var acc := float(n.get_meta("_lod_acc", 0.0)) + delta
	var cnt := int(n.get_meta("_lod_n", 0)) + 1
	var r := rate(n, radius)
	if r == 0 or cnt < r:
		n.set_meta("_lod_acc", minf(acc, MAX_STEP))
		n.set_meta("_lod_n", cnt if r != 0 else 0)
		return 0.0
	n.set_meta("_lod_acc", 0.0)
	n.set_meta("_lod_n", 0)
	return minf(acc, MAX_STEP)


## Frames between updates for a rig: 1, 2 or 4, or 0 (paused).
static func rate(n: Node3D, radius := 2.0) -> int:
	_refresh(n)
	if _cam == null:
		return 1
	var p := n.global_position
	var d := _cam_pos.distance_to(p)
	if d > FREEZE + radius:
		return 0
	for pl in _planes:
		if pl.distance_to(p) > radius:
			return 0   # (off screen)
	if d > FAR + radius:
		return 4
	if d > MID + radius:
		return 2
	return 1


static func _refresh(n: Node) -> void:
	var f := Engine.get_process_frames()
	if f == _frame:
		return
	_frame = f
	var vp := n.get_viewport()
	_cam = vp.get_camera_3d() if vp != null else null
	if _cam != null:
		_cam_pos = _cam.global_position
		_planes.assign(_cam.get_frustum())
