class_name WorkProps
extends RefCounted
## What a villager's work clip is working ON: a person kneeling to fix something gets a sawhorse and planks (or a
## craft mat with bolts and a basket), a harvester a crop bed and a basket, a waterer a bed and a bucket, a
## sower a bed of bare rows. Built from boxes, added as children of the person's Unit so they come and go with it
## (nothing solid: the bed and the bench sit beside the door). The person faces their local -Z; the work is 0.9 m ahead.

const WORK_CLIPS := ["Fixing_Kneeling", "Farm_Harvest", "Farm_Watering", "Farm_PlantSeed"]
const CRAFT := ["weaver", "net-mender", "lamp-maker", "bow-maker", "tanner", "chandler", "potter", "glassblower"]


static func is_work(clip: String) -> bool:
	return clip in WORK_CLIPS


## Add the station for `clip` (and `trade`, may be "") to `unit`.
static func attach(unit: Node3D, clip: String, trade := "") -> void:
	if not is_work(clip):
		return
	var n := Node3D.new()
	n.name = "WorkStation"
	n.position = Vector3(0, 0, -0.95)
	unit.add_child(n)
	if clip == "Fixing_Kneeling":
		if trade in CRAFT or trade == "":
			_craft(n)
		else:
			_timber(n)
	else:
		_bed(n, clip)


static func _wood(dark := false) -> StandardMaterial3D:
	return Models.mat(Color(0.34, 0.22, 0.12) if dark else Color(0.55, 0.38, 0.2))


static func _timber(n: Node3D) -> void:
	var w := _wood()
	var d := _wood(true)
	Models.part(n, Models.box(1.1, 0.1, 0.14), d, Vector3(0, 0.5, 0))                      # the horse's beam
	for sx in [-0.45, 0.45]:
		Models.part(n, Models.box(0.1, 0.55, 0.1), d, Vector3(sx, 0.25, 0.12), Vector3(-0.35, 0, 0))
		Models.part(n, Models.box(0.1, 0.55, 0.1), d, Vector3(sx, 0.25, -0.12), Vector3(0.35, 0, 0))
	Models.part(n, Models.box(0.9, 0.05, 0.22), w, Vector3(0.05, 0.58, 0), Vector3(0, 0.05, 0))   # the plank being cut
	Models.part(n, Models.box(1.0, 0.04, 0.2), w, Vector3(-0.2, 0.03, 0.55), Vector3(0, 0.3, 0))  # offcuts on the ground
	Models.part(n, Models.box(0.8, 0.04, 0.18), w, Vector3(0.45, 0.06, 0.5), Vector3(0, -0.2, 0))
	Models.part(n, Models.box(0.3, 0.14, 0.16), d, Vector3(-0.7, 0.07, 0.1))                # toolbox
	Models.part(n, Models.box(0.32, 0.03, 0.18), Models.mat(Color(0.5, 0.5, 0.52), 0.0, 0.5), Vector3(-0.7, 0.155, 0.1))


static func _craft(n: Node3D) -> void:
	var cloth := [Color(0.7, 0.25, 0.2), Color(0.25, 0.4, 0.6), Color(0.85, 0.78, 0.55)]
	Models.part(n, Models.box(1.5, 0.04, 1.0), Models.mat(Color(0.5, 0.42, 0.3)), Vector3(0, 0.02, 0))     # a work mat
	for i in 3:                                                                                               # bolts and coils laid out
		Models.part(n, Models.box(0.7, 0.1, 0.16), Models.mat(cloth[i]), Vector3(-0.3 + i * 0.12, 0.09 + i * 0.01, -0.28 + i * 0.28),
			Vector3(0, 0.15 * (i - 1), 0))
	_basket(n, Vector3(0.62, 0, 0.1))
	Models.part(n, Models.box(0.35, 0.18, 0.25), _wood(true), Vector3(-0.58, 0.13, 0.28))                  # a tool chest


static func _bed(n: Node3D, clip: String) -> void:
	Models.part(n, Models.box(1.7, 0.14, 1.1), Models.mat(Color(0.26, 0.17, 0.1)), Vector3(0, 0.07, -0.1))
	Models.part(n, Models.box(1.82, 0.12, 0.08), _wood(), Vector3(0, 0.16, -0.68))   # a board edge round it
	Models.part(n, Models.box(1.82, 0.12, 0.08), _wood(), Vector3(0, 0.16, 0.48))
	Models.part(n, Models.box(0.08, 0.12, 1.1), _wood(), Vector3(-0.9, 0.16, -0.1))
	Models.part(n, Models.box(0.08, 0.12, 1.1), _wood(), Vector3(0.9, 0.16, -0.1))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(clip)
	var green := Models.mat(Color(0.3, 0.55, 0.2))
	var ripe := Models.mat(Color(0.8, 0.6, 0.15) if clip == "Farm_Harvest" else Color(0.35, 0.6, 0.22))
	for ix in 6:
		for iz in 3:
			if clip == "Farm_PlantSeed" and rng.randf() < 0.6:
				continue   # (a sower's rows are mostly bare)
			var h := rng.randf_range(0.18, 0.4) if clip != "Farm_PlantSeed" else 0.12
			Models.part(n, Models.box(0.08, h, 0.08), ripe if (ix + iz) % 2 == 0 else green,
				Vector3(-0.65 + ix * 0.26, 0.14 + h * 0.5, -0.45 + iz * 0.38), Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * 3.0, 0.0))
	if clip == "Farm_Watering":
		var b := Models.mat(Color(0.45, 0.3, 0.16))
		Models.part(n, Models.cyl(0.17, 0.14, 0.3), b, Vector3(1.15, 0.15, 0.1))
		Models.part(n, Models.cyl(0.18, 0.18, 0.03), Models.mat(Color(0.2, 0.3, 0.45)), Vector3(1.15, 0.31, 0.1))   # water
	else:
		_basket(n, Vector3(1.15, 0, 0.1))


static func _basket(n: Node3D, at: Vector3) -> void:
	var m := Models.mat(Color(0.62, 0.45, 0.22))
	Models.part(n, Models.cyl(0.26, 0.2, 0.26), m, at + Vector3(0, 0.13, 0))
	Models.part(n, Models.box(0.46, 0.04, 0.46), Models.mat(Color(0.5, 0.35, 0.16)), at + Vector3(0, 0.26, 0), Vector3(0, 0.78, 0))
