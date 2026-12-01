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
	# loot window: take one, claim all, bag full leftovers
	Wardrobe.bag.fill("")
	var r := LootUI.take_one(["a@1:rare", "b@1:rare", "c@1:rare"], 1)
	if not r[0] or r[1] != ["a@1:rare", "c@1:rare"] or Wardrobe.bag[0] != "b@1:rare":
		fails += 1
		print("FAIL take_one")
	Wardrobe.bag.fill("x")
	r = LootUI.take_one(["a@1:rare"], 0)
	if r[0] or r[1] != ["a@1:rare"]:
		fails += 1
		print("FAIL take_one full")
	r = LootUI.take_one(["a@1:rare"], 5)
	if r[0]:
		fails += 1
		print("FAIL take_one range")
	Wardrobe.bag.fill("")
	var ca := Wardrobe.take_into_bag(["a@1:rare", "b@1:rare"])   # (claim all = take_into_bag; leftovers stay)
	if not ca.is_empty() or Wardrobe.bag[1] != "b@1:rare":
		fails += 1
		print("FAIL claim all")
	Wardrobe.bag.fill("x")
	Wardrobe.bag[3] = ""
	ca = Wardrobe.take_into_bag(["a@1:rare", "b@1:rare"])
	if ca != ["b@1:rare"]:
		fails += 1
		print("FAIL claim all full")
	print("loot_pickup_check: %s" % ("OK" if fails == 0 else "FAILED"))
	quit(fails)
