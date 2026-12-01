extends SceneTree
## Headless check of the progression formulas (docs/GEAR_PROGRESSION.md).
## Run: Godot --headless --path <project> --script res://scripts/dev/progression_check.gd

const Prog := preload("res://scripts/data/progression.gd")
const GD := preload("res://scripts/data/game_data.gd")

const LEVELS := [1, 3, 5, 7, 9, 12, 15, 17, 20]
const RANKS := ["normal", "elite", "miniboss", "dungeon_boss"]
const HIT_RANKS := ["normal", "elite", "dungeon_boss"]

var failures: Array[String] = []


func _init() -> void:
	_print_power_table()
	_print_mob_table()
	_check_reference_stats()
	_check_full_set_identity()
	_check_xp_and_mitigation()
	_check_monster_roster()

	if failures.is_empty():
		print("PROGRESSION CHECK: PASS")
		quit(0)
	else:
		print("PROGRESSION CHECK: FAIL (%d)" % failures.size())
		for f in failures:
			print("  - " + f)
		quit(1)


func _fail(msg: String) -> void:
	failures.append(msg)


func _print_power_table() -> void:
	print("P(L) = 1.15^(L-20):")
	for L in LEVELS:
		print("  L%2d  P = %.3f" % [L, Prog.P(float(L))])


func _print_mob_table() -> void:
	print("Mobs: hp [normal elite miniboss dungeon_boss] | hit [normal elite dungeon_boss]")
	for L in LEVELS:
		var hp_parts: Array[String] = []
		for r in RANKS:
			hp_parts.append(str(roundi(Prog.mob(float(L), r)["hp"])))
		var hit_parts: Array[String] = []
		for r in HIT_RANKS:
			hit_parts.append(str(roundi(Prog.mob(float(L), r)["hit"])))
		print("  L%2d  hp %s | hit %s" % [L, ", ".join(hp_parts), ", ".join(hit_parts)])


func _check_reference_stats() -> void:
	for cid in GD.CLASSES.keys():
		var want: Dictionary = GD.CLASSES[cid]["stats"]
		var got: Dictionary = Prog.reference_stats(cid, 20.0)
		for key in want.keys():
			var a := float(got.get(key, NAN))
			var b := float(want[key])
			if not (absf(a - b) < 1e-6):
				_fail("reference_stats(%s, 20).%s = %s, want %s" % [cid, key, a, b])


func _check_full_set_identity() -> void:
	for cid in GD.CLASSES.keys():
		for L in [1, 10, 20]:
			var worn: Array = []
			for slot in Prog.ARMOR_SLOTS:
				worn.append({"slot": slot, "ilvl": L, "rarity": "rare"})
			var hero: Dictionary = Prog.hero_stats(cid, float(L), worn)
			var ref: Dictionary = Prog.reference_stats(cid, float(L))
			for key in ref.keys():
				var a := float(hero.get(key, NAN))
				var b := float(ref[key])
				if not (absf(a - b) <= 1e-6 * maxf(1.0, absf(b))):
					_fail("hero_stats(%s, %d, full set) .%s = %s, reference %s" % [cid, L, key, a, b])


func _check_xp_and_mitigation() -> void:
	if Prog.xp_to_next(1) != 400:
		_fail("xp_to_next(1) = %d, want 400" % Prog.xp_to_next(1))
	for L in [1, 20]:
		var armor := 4000.0 * Prog.P(float(L))
		var m: float = Prog.mitigation(armor, float(L))
		if not (absf(m - 0.5) < 1e-9):
			_fail("mitigation(4000*P(%d), %d) = %s, want 0.5" % [L, L, m])


## Every WorldData.MONSTERS entry must resolve to real mob numbers (rank and archetype keys valid).
func _check_monster_roster() -> void:
	for id in WorldData.MONSTERS.keys():
		var m: Dictionary = WorldData.MONSTERS[id]
		var stats: Dictionary = Prog.mob(float(m["level_min"]), m["rank"], m["archetype"])
		if stats.is_empty():
			_fail("monster %s: mob() returned empty" % id)
