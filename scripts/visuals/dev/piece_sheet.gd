extends SceneTree
## Review sheet for outfit pieces (dev): every dressed body (rows: human man, woman, elf man, woman) from the
## front 3/4, the side, the back and mid-stride (columns), rendered by the game's own CharModel.
##   Godot --path . --resolution 420x420 --script res://scripts/visuals/dev/piece_sheet.gd -- --out=<png>
##     [--chest=<item>] [--legs=<item>] [--feet=<item>] [--hands=<item>] [--shoulders=<item>] [--cell=420]
##     [--row=N] [--col=N] [--zoom=1] [--ty=0.3] [--tx=0] [--view=front|hands|shoulders] [--focus=<bone>]
## (--ty, --tx: the height and the sideways offset the camera looks at, metres; --zoom < 1 closer. Defaults
## frame the boots. --view=hands: the front, both sides and a sword combo (the fingers gripping), for gloves;
## --focus=<bone> aims at that bone in each view (--focus alone: each hand view's own hand), --ty then lifts
## the aim: gloves are reviewed with --view=hands --focus --ty=0 --zoom=0.3.
## --view=shoulders: idle from the front 3/4, side and back, walking, then the clips that lift the arms
## highest (each posed at its frame with an arm most raised: where a pad meets the head), aimed at the neck:
## pauldrons are reviewed with --shoulders=<item> --view=shoulders --zoom=0.8.)
const BODIES := [["human", "Male"], ["human", "Female"], ["elf", "Male"], ["elf", "Female"]]
const VIEWS := [[35.0, "Idle"], [90.0, "Idle"], [180.0, "Idle"], [90.0, "Walk"]]
const HAND_VIEWS := [[25.0, "Idle", "hand_l"], [-90.0, "Idle", "hand_l"], [-155.0, "Idle", "hand_l"],
	[-20.0, "Sword_Regular_Combo", "hand_r"]]
const SHOULDER_VIEWS := [[30.0, "Idle"], [90.0, "Idle"], [160.0, "Idle"], [60.0, "Jog_Fwd"],
	[-25.0, "Sword_Regular_Combo", "max"], [80.0, "Sword_Regular_Combo", "max"], [-30.0, "Sword_Heavy_Combo", "max"],
	[-35.0, "Sword_Dash", "max"], [25.0, "Zombie_Scratch", "max"], [-60.0, "Melee_Hook", "max"],
	[15.0, "OverhandThrow", "max"], [45.0, "Pistol_Aim_Up", "max"]]

## --view=waist: idle from the front 3/4, side and back, then mid-stride and the clips that lift a knee
## (posed at the frame with a thigh most raised: where a belt plate meets the leg), aimed at the pelvis.
const WAIST_VIEWS := [[30.0, "Idle"], [90.0, "Idle"], [180.0, "Idle"], [70.0, "Jog_Fwd"], [70.0, "Walk"],
	[-30.0, "Sword_Regular_Combo", "knee"], [80.0, "Sword_Heavy_Combo", "knee"], [60.0, "Sword_Dash", "knee"]]

var _ap: AnimationPlayer


func _init():
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := String(a).trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var cell := int(args.get("cell", "420"))
	root.size = Vector2i(cell, cell)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.45, 0.47, 0.5)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.64, 0.7)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-45), deg_to_rad(30), 0)
	sun.light_energy = 1.3
	root.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 30
	root.add_child(cam)
	var view := String(args.get("view", ""))
	if view == "shoulders" and not args.has("focus"):
		args["focus"] = "neck_01"
	if view == "waist" and not args.has("focus"):
		args["focus"] = "pelvis"
	var rows: Array = range(BODIES.size()) if not args.has("row") else [int(args["row"])]
	var views: Array = HAND_VIEWS if view == "hands" else (SHOULDER_VIEWS if view == "shoulders" else
		(WAIST_VIEWS if view == "waist" else VIEWS))
	var cols: Array = range(views.size()) if not args.has("col") else [int(args["col"])]
	var sheet := Image.create(cell * cols.size(), cell * rows.size(), false, Image.FORMAT_RGBA8)
	for ri in rows.size():
		var r: int = rows[ri]
		var cm := CharModel.create_dressed({"race": BODIES[r][0], "body": BODIES[r][1],
			"chest": args.get("chest", "emberguard_top"), "legs": args.get("legs", "emberguard_legs"),
			"feet": args.get("feet", "warrior_boots"), "hands": args.get("hands", ""),
			"shoulders": args.get("shoulders", ""), "waist": args.get("waist", ""), "head": args.get("head", "")})
		root.add_child(cm)
		for ci in cols.size():
			var c: int = cols[ci]
			var v: Array = views[c]
			var posed := v.size() > 2 and String(v[2]) in ["max", "knee"]
			if posed:
				_pose_raised(cm, String(v[1]), String(v[2]) == "knee")
			else:
				if _ap != null:
					_ap.stop()
				cm.tree.active = true
				cm.play_loop(v[1])
			cm.rotation.y = PI + deg_to_rad(v[0])
			var tgt := Vector3(float(args.get("tx", "0")), float(args.get("ty", "0.3")), 0)
			cam.look_at_from_position(tgt + Vector3(0, 0.25, 1.55) * float(args.get("zoom", "1")), tgt)
			for i in (8 if v[1] == "Idle" or posed else 24) + (24 if ci == 0 else 0):   # (a new body: time to settle)
				await process_frame
			if args.has("focus"):      # (the camera on a bone where the pose has put it: --focus=hand_l, or the view's)
				var sk := cm.skeleton
				var bn := String(v[2]) if args["focus"] == "true" and v.size() > 2 else String(args["focus"])
				var bi := sk.find_bone(bn)
				if bi >= 0:
					tgt = sk.global_transform * sk.get_bone_global_pose(bi).origin + Vector3(0, float(args.get("ty", "0")), 0)
					cam.look_at_from_position(tgt + Vector3(0, 0.25, 1.55) * float(args.get("zoom", "1")), tgt)
					for i in 2:            # (frames drawn from the moved camera: one frame isn't always enough)
						await RenderingServer.frame_post_draw
			var img := root.get_viewport().get_texture().get_image()
			img.convert(Image.FORMAT_RGBA8)
			sheet.blit_rect(img, Rect2i(0, 0, cell, cell), Vector2i(ci * cell, ri * cell))
		cm.queue_free()
		_ap = null
		await process_frame
	sheet.save_png(args.get("out", "/tmp/sheet.png"))
	quit()


## Hold the clip at its frame with an arm raised highest (the smallest angle between an upper arm and the
## torso's up): the tree is paused, a player of the same clips poses the skeleton.
func _pose_raised(cm: CharModel, clip: String, knee := false) -> void:
	if not cm.tree.has_animation(clip):
		return
	cm.tree.active = false
	if _ap == null:
		_ap = AnimationPlayer.new()
		cm.tree.get_parent().add_child(_ap)
		_ap.root_node = NodePath("..")
		_ap.add_animation_library("", CharModel._library())
	_ap.play(clip, -1, 0.0)
	var sk := cm.skeleton
	var length := _ap.current_animation_length
	var best := 0.0
	var best_a := 9.0
	var n := maxi(1, int(length * 30.0))
	for i in n + 1:
		var t := length * float(i) / float(n)
		_ap.seek(t, true)
		var up := (sk.get_bone_global_pose(sk.find_bone("neck_01")).origin -
			sk.get_bone_global_pose(sk.find_bone("spine_03")).origin).normalized()   # (the torso's up: clips lean)
		for s in ["l", "r"]:     # (knee: the thigh most raised instead of the arm)
			var a := sk.get_bone_global_pose(sk.find_bone(("thigh_" if knee else "upperarm_") + s)).origin
			var b := sk.get_bone_global_pose(sk.find_bone(("calf_" if knee else "lowerarm_") + s)).origin
			var ang := (b - a).normalized().angle_to(up)
			if ang < best_a:
				best_a = ang
				best = t
	_ap.seek(best, true)
	print("[sheet] %s: an arm %.0f deg from the torso's up at %.2f s" % [clip, rad_to_deg(best_a), best])
