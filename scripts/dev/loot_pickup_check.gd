extends SceneTree
## Headless check of bag pickup (Wardrobe.take_into_bag): fits, partial fit when full.
## Run: Godot --headless --path <project> --script res://scripts/dev/loot_pickup_check.gd

func _init() -> void:
	Wardrobe.no_save = true
	Wardrobe.ensure_loaded()
	var fails := 0
	Wardrobe.bag.fill("")
	var l := Wardrobe.take_into_bag(["a@1:rare", "b@1:rare"])
	if not l.is_empty() or Wardrobe.bag[0] != "a@1:rare" or Wardrobe.bag[1] != "b@1:rare":
		fails += 1
		print("FAIL fit")
	Wardrobe.bag.fill("x")
	Wardrobe.bag[5] = ""
	l = Wardrobe.take_into_bag(["a@1:rare", "b@1:rare"])
	if l != ["b@1:rare"] or Wardrobe.bag[5] != "a@1:rare":
		fails += 1
		print("FAIL partial")
	print("loot_pickup_check: %s" % ("OK" if fails == 0 else "FAILED"))
	quit(fails)
