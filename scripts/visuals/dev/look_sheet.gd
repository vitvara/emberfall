extends SceneTree
## Review sheet for hero appearance (dev): rows = bodies (human man, woman, elf man, woman), columns = looks,
## rendered by the game's own CharModel.
##   Godot --path . --resolution 360x360 --script res://scripts/visuals/dev/look_sheet.gd -- --out=<png>
##     --looks="weight=-1|weight=0|weight=1"    (columns: ';'-free specs, k=v joined by ',', split by '|')
##     [--rows=0,1,2,3] [--angle=20] [--zoom=1] [--ty=1.0] [--cell=360] [--clip=Idle]
##     [--outfit=Ranger|Peasant [--regions]] (an outfit NPC: see below)
##     [--chest=<item>] [--legs=<item>] [--feet=..] [--hands=..] [--shoulders=..] [--waist=..] [--head=..]
## A look spec takes the Appearance keys (indexes: hair, hair_color, eyes, skin, detail, beard; weight -1..1)
## and also angle=<deg> for that column alone.
const BODIES := [["human", "Male"], ["human", "Female"], ["elf", "Male"], ["elf", "Female"]]


func _init():
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := String(a).trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var cell := int(args.get("cell", "360"))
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
	var rows: Array = []
	for r in String(args.get("rows", "0,1,2,3")).split(","):
		rows.append(int(r))
	var looks := String(args.get("looks", "weight=0")).split("|")
	var sheet := Image.create(cell * looks.size(), cell * rows.size(), false, Image.FORMAT_RGBA8)
	for ri in rows.size():
		for ci in looks.size():
			var spec := {}
			for kv in looks[ci].split(",", false):
				var p := kv.split("=")
				spec[p[0]] = p[1] if p.size() > 1 else "1"
			var d := {"race": BODIES[rows[ri]][0], "body": BODIES[rows[ri]][1]}
			for slot in ["chest", "legs", "feet", "hands", "shoulders", "waist", "head"]:
				d[slot] = args.get(slot, "")
			var lk := {}
			for k in spec:
				if k in Appearance.KEYS:
					lk[k] = float(spec[k])
			d["look"] = lk
			var t0 := Time.get_ticks_msec()
			var cm: CharModel
			if spec.has("role"):      # an NPC made for a role (OutfitDye.npc): role=<role>, seed=<n>
				var n := OutfitDye.npc(String(spec["role"]), int(spec.get("seed", str(ci + 1))) + ri * 101)
				n["show_regions"] = args.has("regions")
				cm = CharModel.create_outfit(n)
			elif args.has("outfit") or spec.has("outfit"):
				# an outfit NPC: c.<region>=<colour>, p.<region>=<kind>:<size>:<strength>:<colour>, tex=1, wear=0.5,
				# preset=<OutfitDye preset>, hood, pauldron; --regions shows the regions in false colours
				d["outfit"] = String(spec.get("outfit", args.get("outfit", "Peasant")))
				var dye := {"colors": {}, "patterns": {}, "tex": int(spec.get("tex", "0")), "wear": float(spec.get("wear", "0"))}
				for k in spec:
					if String(k).begins_with("c."):
						dye["colors"][String(k).substr(2)] = spec[k]
					elif String(k).begins_with("p."):
						var pp := String(spec[k]).split(":")
						dye["patterns"][String(k).substr(2)] = [pp[0], float(pp[1]), float(pp[2]), pp[3]]
				d["dye"] = dye
				d["hood"] = spec.has("hood")
				d["pauldron"] = spec.has("pauldron")
				d["show_regions"] = args.has("regions")
				cm = CharModel.create_outfit(d)
			else:
				cm = CharModel.create_dressed(d)
			print("[look] row %d col %d: %d ms" % [ri, ci, Time.get_ticks_msec() - t0])
			root.add_child(cm)
			cm.play_loop(String(args.get("clip", "Idle")))
			cm.rotation.y = PI + deg_to_rad(float(spec.get("angle", args.get("angle", "20"))))
			var tgt := Vector3(0, float(args.get("ty", "1.0")), 0)
			cam.look_at_from_position(tgt + Vector3(0, 0.15, 5.2) * float(args.get("zoom", "1")), tgt)
			for i in 20:
				await process_frame
			var img := root.get_viewport().get_texture().get_image()
			img.convert(Image.FORMAT_RGBA8)
			sheet.blit_rect(img, Rect2i(0, 0, cell, cell), Vector2i(ci * cell, ri * cell))
			cm.queue_free()
			await process_frame
	sheet.save_png(args.get("out", "/tmp/look_sheet.png"))
	quit()
