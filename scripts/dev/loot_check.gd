extends SceneTree
## Headless check of the loot roll (scripts/core/loot.gd, GEAR_PROGRESSION §4 Loot / Phase 4).
## Run: Godot --headless --path <project> --script res://scripts/dev/loot_check.gd

const N := 20000

var failures: Array[String] = []


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345

	# Done-when: a level-5 elite drops a level-6 uncommon or rare piece of the right tier.
	var drops := 0
	var wearable := 0
	var rarities := {}
	for i in N:
		var d: Array[String] = Loot.roll(5, "elite", "leather", rng)
		for inst in d:
			drops += 1
			if Items.ilvl_of(inst) != 6:
				_fail("elite L5 drop ilvl %d != 6 (%s)" % [Items.ilvl_of(inst), inst])
			if not Items.base_of(inst).begins_with("orchard_"):
				_fail("elite L5 drop not Orchard Hand tier: " + inst)
			if not Items.has(Items.base_of(inst)):
				_fail("unknown item " + inst)
			var r := inst.get_slice(":", 1)
			rarities[r] = int(rarities.get(r, 0)) + 1
			if Items.armor_type_of(Items.base_of(inst)) == "leather":
				wearable += 1
	var rate := float(drops) / N
	print("elite L5: drop rate %.3f (want 0.40), rarities %s, leather share %.2f" % [rate, rarities, float(wearable) / max(drops, 1)])
	if absf(rate - 0.40) > 0.02:
		_fail("elite drop rate %.3f" % rate)
	if rarities.has("common"):
		_fail("elite dropped common")

	# normal mob ~10%; mini-boss always; dungeon boss 2 items
	var nd := 0
	for i in N:
		nd += Loot.roll(2, "normal", "cloth", rng).size()
	print("normal L2: drop rate %.3f (want 0.10)" % (float(nd) / N))
	if absf(float(nd) / N - 0.10) > 0.01:
		_fail("normal drop rate")
	if Loot.roll(8, "miniboss", "plate", rng).size() != 1:
		_fail("miniboss must drop 1")
	var boss: Array[String] = Loot.roll(9, "dungeon_boss", "cloth", rng)
	print("dungeon boss L9: ", boss)
	if boss.size() != 2 or Items.ilvl_of(boss[0]) != 12:
		_fail("dungeon boss must drop 2 at ilvl 12")

	# 3:1 wearable weighting in a mixed tier: share of hero-type pieces = 3k / (3k + rest)
	for t in Loot.TIERS:
		var ids := Loot.pool(t)
		var types := {}
		for id in ids:
			types[Items.armor_type_of(id)] = int(types.get(Items.armor_type_of(id), 0)) + 1
		if types.size() < 2:
			continue
		var at: String = types.keys()[0]
		var k := float(types[at])
		var want := 3.0 * k / (3.0 * k + ids.size() - k)
		var hit := 0
		for i in 4000:
			if Items.armor_type_of(Loot.pick(ids, at, rng)) == at:
				hit += 1
		print("%s: %s share %.2f (want %.2f) %s" % [t["prefix"], at, hit / 4000.0, want, types])
		if absf(hit / 4000.0 - want) > 0.03:
			_fail("weighting in " + String(t["prefix"]))

	# tiers
	for pair in [[1, "farmhand"], [3, "shepherd"], [5, "orchard"], [8, "moonward"], [15, "moonward"]]:
		if Loot.tier_for_level(pair[0])["prefix"] != pair[1]:
			_fail("tier for L%d" % pair[0])
	if Loot.roll(9, "miniboss", "", rng, "Millbrook")[0].begins_with("farmhand_") == false:
		_fail("zone override")
	for t in Loot.TIERS:
		if Loot.pool(t).size() < 7:
			_fail("tier %s has %d pieces" % [t["prefix"], Loot.pool(t).size()])

	if failures.is_empty():
		print("LOOT CHECK: PASS")
		quit(0)
	else:
		print("LOOT CHECK: FAIL (%d)" % failures.size())
		for f in failures.slice(0, 10):
			print("  - " + f)
		quit(1)


func _fail(msg: String) -> void:
	failures.append(msg)
