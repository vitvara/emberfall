extends SceneTree
## Bake the build shapes (BodyShape) of every worn mesh for every body into res://assets/chars/shape/, so a
## heavy or slim hero never works them out in the game (a helmet takes seconds). Run again whenever a piece,
## a hair or the field changes (BodyShape.FIELD_VERSION):
##   Godot --headless --path . --script res://scripts/visuals/dev/bake_shapes.gd
## Each body (human man, woman, elf man, woman) is dressed in: each mesh piece alone (one item per piece's
## mesh), each hair style with a beard (bare head and under a hood), and each outfit NPC (OutfitDye) with each hair. Files this bake didn't write are removed.
const BODIES := [["human", "Male"], ["human", "Female"], ["elf", "Male"], ["elf", "Female"]]


func _init():
	BodyShape.bake_dir = BodyShape.BAKE_DIR
	DirAccess.make_dir_recursive_absolute(BodyShape.BAKE_DIR)
	var before := {}
	for f in DirAccess.get_files_at(BodyShape.BAKE_DIR):
		if f.ends_with(".bin"):
			before[f] = true
	# one item for each piece mesh (all items of a slot share their mesh)
	var by_mesh := {}
	var hood := ""
	for id in Items.ITEMS:
		var it: Dictionary = Items.ITEMS[id]
		if it.has("mesh"):
			by_mesh[String(it["slot"]) + ":" + String(it["mesh"])] = id
			if String(it["mesh"]) == "hood":
				hood = id
	var t0 := Time.get_ticks_msec()
	for b in BODIES:
		var race: String = b[0]
		var sex: String = b[1]
		var dresses := []
		for k in by_mesh:
			dresses.append({String(k).get_slice(":", 0): by_mesh[k]})
		for i in Appearance.hair_styles(race, sex).size():
			dresses.append({"look": {"hair": i, "beard": 1}})
			if hood != "":
				dresses.append({"look": {"hair": i, "beard": 1}, "head": hood})
		for d in dresses:
			d["race"] = race
			d["body"] = sex
			var lk: Dictionary = d.get("look", {})
			lk["weight"] = 1.0
			d["look"] = lk
			var cm := CharModel.create_dressed(d)
			cm.free()
		# outfit NPCs (CharModel.create_outfit): each outfit, each hair, with the hood and pauldron when it has them
		for outfit in OutfitDye.OUTFITS:
			for i in Appearance.hair_styles(race, sex).size():
				for hooded in ([false, true] if outfit == "Ranger" else [false]):
					var n := CharModel.create_outfit({"race": race, "body": sex, "outfit": outfit, "hood": hooded,
						"pauldron": hooded, "look": {"hair": i, "beard": 1, "weight": 1.0}})
					n.free()
		print("[bake] %s %s done (%d s)" % [race, sex, (Time.get_ticks_msec() - t0) / 1000])
	var old := 0
	for f in before:
		if not BodyShape.written.has(f):
			DirAccess.remove_absolute(BodyShape.BAKE_DIR + f)
			old += 1
	print("[bake] %d shape files in %s (%d old ones removed)" % [BodyShape.written.size(), BodyShape.BAKE_DIR, old])
	quit()
