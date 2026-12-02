class_name CreatureRig
extends Node3D
## A creature monster from a generated glb (art/models/quadruped.py): its AnimationPlayer clips idle / run /
## bite / die (+ lash for the Rat Queen; the boar's "bite" is a tusk gore), driven from the Unit like MobRig. Run speed follows how fast the unit actually moves.
## Birds (art/models/bird.py, the crow) name their clips idle / fly / glide / peck / die: "run" plays fly and "bite"
## plays peck (ALIAS). The fly clip flaps in place at standing height; lifting the bird is the flying code's job.
## Without the glb (headless realm, pack not built) it is a plain stand-in blob.

const RUN_SPEED := 1.7   # m/s the "run" clip was made for
const ALIAS := {"run": "fly", "bite": "peck"}   # bird clip names, used when the glb has no run / bite

var unit: Unit
var _ap: AnimationPlayer
var _cur := ""
var _once := 0.0
var _last := Vector3.ZERO
var _speed := 0.0
var _dead := false
var _attacks := 0   # attacks played so far: a glb with a "lash" clip uses it for every 3rd (heavy action: always)
## The body's footprint radius (m): the blob shadow's, which each creature's shadow_r is tuned to (the rat's
## is the half-width of its body). Unit.setup_mob takes it as the hit / pick / reach radius.
var foot_r := 0.5


static func available(path: String) -> bool:
	return ResourceLoader.exists(path)


func build(path: String, scale_k := 1.0, shadow_r := 0.5) -> CreatureRig:
	var scene: PackedScene = load(path) as PackedScene if ResourceLoader.exists(path) else null   # (null: missing or failed import → the capsule below, never an invisible mob)
	if scene != null:
		var root := scene.instantiate() as Node3D
		root.scale = Vector3.ONE * scale_k
		root.rotation.y = PI   # the glbs face +Z (glTF); a Unit's front is -Z, so without this every creature fought with its tail toward you
		add_child(root)
		_ap = root.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if _ap != null:
			for n in ["idle", "run", "fly", "glide"]:
				if _ap.has_animation(n):
					_ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
			_ap.get_animation("die").loop_mode = Animation.LOOP_NONE if _ap.has_animation("die") else 0
			_play("idle")
	else:
		Models.part(self, Models.capsule(0.25, 0.7 * scale_k), Models.mat(Color(0.35, 0.28, 0.22)),
			Vector3(0, 0.3 * scale_k, 0), Vector3(PI / 2.0, 0, 0))
	foot_r = shadow_r * scale_k
	add_child(Models.blob_shadow(foot_r))
	return self


func _clip(name: String) -> String:
	if _ap != null and not _ap.has_animation(name) and ALIAS.has(name) and _ap.has_animation(ALIAS[name]):
		return ALIAS[name]
	return name


func _play(clip: String, speed := 1.0) -> void:
	clip = _clip(clip)
	if _ap == null or not _ap.has_animation(clip):
		return
	if _cur != clip:
		_ap.play(clip, 0.12)
		_cur = clip
	_ap.speed_scale = speed


## One-shot action from the game ("heavy" etc.): the bite; creatures with a "lash" clip (Rat Queen) swing
## it on "heavy" and on every 3rd attack.
func play(action: String, _target: Unit = null) -> void:
	if _ap == null or unit == null or not unit.alive or not _ap.has_animation(_clip("bite")):
		return
	_attacks += 1
	var clip := _clip("bite")
	if _ap.has_animation("lash") and (action == "heavy" or _attacks % 3 == 0):
		clip = "lash"
	_cur = ""
	_ap.play(clip, 0.05)
	_cur = clip
	_ap.speed_scale = 1.0
	_once = _ap.get_animation(clip).length


func hit(_fraction: float) -> void:
	pass   # no flinch clip yet


func _process(delta: float) -> void:
	if unit == null:
		unit = get_parent() as Unit
		if unit == null:
			return
		_last = unit.flat_pos()
	if _ap == null:
		return
	if not unit.alive:
		if not _dead:
			_dead = true
			_cur = ""
			_play("die")
		return
	var flat := unit.flat_pos()
	var v := flat.distance_to(_last) / maxf(delta, 0.001)
	_last = flat
	_speed = lerpf(_speed, v, clampf(delta * 10.0, 0.0, 1.0))
	_once -= delta
	if _once > 0.0:
		return
	if _speed > 0.3:
		var flap := _clip("run") != "run"   # (a wingbeat keeps its own tempo, roughly)
		_play("run", clampf(_speed / RUN_SPEED, 0.8, 1.3) if flap else clampf(_speed / RUN_SPEED, 0.6, 2.2))
	else:
		_play("idle")
