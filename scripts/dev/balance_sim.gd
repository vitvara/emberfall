extends Node
## T1, the balance test (docs/GEAR_PROGRESSION.md §8 Phase 2). Headless, fixed step.
## One hero (reference gear of its level, bot rotation) against one leveled mob, for every
## archetype x class x hero level x rank x level gap, several seeds. Writes art/out/balance.csv and prints the cells
## outside +-20% of the §4 targets.
##
## Run: Godot --headless --path <project> res://scenes/dev/balance_sim.tscn [-- --seeds=3 --out=res://art/out/balance.csv
##      --classes=warden,arms --levels=1,10 --ranks=normal --gaps=0 --archetypes=balanced,swarm]
## (--archetypes defaults to every key of Progression.ARCHETYPE.)
##
## TTK: seconds from the first tick until the mob dies (heroes that die first: mob HP / their DPS so far).
## hero_dps: mob HP removed per second (overkill not counted, so TTK = mob HP / hero_dps); mob_dps: hero HP
## lost per second in the same fight (after armour, dodge and absorbs).
## TTD: a second run where the hero stands still and does nothing: seconds until the mob kills it.
## Targets follow the level gap: mob HP scales by P(mob level), hero DPS by P(hero level), so
## ttk_target = TTK[rank] x arch.hp x TTK_ROLE x G^(mob - hero) and ttd_target = TTD[rank] x TTD_ARMOR[class]
## / arch.dmg x G^(hero - mob), each with the G5 armour shift of the gap (Progression.ttk_target / ttd_target, C2.6).
## TTD targets are for a lone damage hero (arms plate, blademaster leather, arcanist cloth); the dungeon boss's
## is the tank's 20 s.

const CLASSES := ["warden", "arms", "blademaster", "oracle", "arcanist"]
const LEVELS := [1, 5, 10, 15, 20]
const RANKS := ["normal", "elite", "miniboss", "dungeon_boss"]
const GAPS := [-3, 0, 3]
const STEP := 0.05
const TTD_CAP := 600.0
const DAMAGE_CLASSES := ["arms", "blademaster", "arcanist"]

var _rows: Array = []
var _archetypes: Array = []


## Counts the hero's damage on the mob by school: the TTK target's armour part (G5) needs the physical share.
class SimWorld extends RaidWorld:
	var phys := 0.0
	var other := 0.0

	func on_damage(target: Unit, source: Unit, amount: float, absorbed: float, crit: bool, _label: String,
			school := "physical") -> void:
		super(target, source, amount, absorbed, crit, _label, school)
		if target.team == "enemy" and source != null and source.team == "party":
			if school == "physical":
				phys += amount
			else:
				other += amount


## A party bot fighting alone in the open: the class rotations of BotBrain, but no raid positioning
## (melee walk into reach, casters stand and cast and blink out of melee with Flicker), and the healer fights
## with Smite, healing itself when low.
class SoloBrain extends BotBrain:
	var foe: Unit

	func _init(u: Unit, w, f: Unit) -> void:
		super(u, w, 1.0)
		foe = f

	func _choose_target() -> void:
		unit.target = foe if foe.alive else null

	func _position(delta: float) -> bool:
		if not foe.alive:
			return false
		# Played well (C2.6): a caster blinks out of melee when Flicker is ready, then casts again
		if unit.role == GameData.ROLE_RANGED and not unit.is_casting() and unit.in_range(foe, GameData.MELEE_RANGE) \
				and unit.can_use("flicker", null) == "":
			var away := unit.flat_pos() - foe.flat_pos()
			if away.length() > 0.01:
				unit.rotation.y = atan2(-away.x, -away.z)
			if _try("flicker"):
				return true
		var reach := GameData.SPELL_RANGE - 2.0
		if unit.role == GameData.ROLE_TANK or unit.role == GameData.ROLE_MELEE:
			reach = GameData.MELEE_RANGE - 1.0
		if unit.in_range(foe, reach):
			unit.face_toward(foe)
			return false
		unit.move_toward_point(foe.flat_pos(), delta, GameData.MOVE_SPEED)
		return true

	## Played well: the tank also spends Shield Bash and Thunder Leap (in place) on a lone foe.
	func _act_tank() -> void:
		super()
		if not foe.alive or not unit.in_range(foe, GameData.MELEE_RANGE):
			return
		if unit.resource >= 40.0 and _try("shield_bash", foe):
			return
		_try_ground("thunder_leap", foe.flat_pos())

	func _act_healer(moving: bool) -> void:
		if not foe.alive:
			return
		unit.face_toward(foe)
		if unit.hp_pct() < 0.35:
			_try("final_prayer")
		if unit.hp_pct() < 0.6 and not unit.has_aura("ward_of_dawn") and _try("ward_of_dawn", unit):
			return
		if moving:
			return
		if unit.hp_pct() < 0.5 and _try("flash_mend", unit):
			return
		_try("smite", foe)


func _ready() -> void:
	var args := _parse_args()
	var seeds := int(args.get("seeds", "3"))
	var out_path: String = args.get("out", "res://art/out/balance.csv")
	var classes: Array = _list(args, "classes", CLASSES)
	var levels: Array = _list(args, "levels", LEVELS).map(func(x): return int(x))
	var ranks: Array = _list(args, "ranks", RANKS)
	var gaps: Array = _list(args, "gaps", GAPS).map(func(x): return int(x))
	_archetypes = _list(args, "archetypes", Progression.ARCHETYPE.keys())
	var t0 := Time.get_ticks_msec()
	for arch in _archetypes:
		for cid in classes:
			for hl in levels:
				for rank in ranks:
					for g in gaps:
						var ml := clampi(hl + g, 1, Progression.LEVEL_CAP)
						_rows.append(_cell(cid, hl, ml, rank, seeds, arch))
				await get_tree().process_frame   # (lets the units' deferred nameplate calls run before the next batch)
			print("[balance] %s / %s done (%.0f s)" % [arch, cid, (Time.get_ticks_msec() - t0) / 1000.0])
	_write_csv(out_path)
	_summary()
	print("[balance] %d rows -> %s in %.0f s" % [_rows.size(), out_path, (Time.get_ticks_msec() - t0) / 1000.0])
	get_tree().quit()


# ------------------------------------------------------------------ one cell

func _cell(cid: String, hl: int, ml: int, rank: String, seeds: int, arch: String) -> Dictionary:
	var wins := 0
	var ttk_sum := 0.0
	var ttd_sum := 0.0
	var hero_dps_sum := 0.0
	var mob_dps_sum := 0.0
	var phys_sum := 0.0
	var other_sum := 0.0
	for s in seeds:
		seed(7000 + s * 131 + hl * 7 + ml)
		var f := _run(cid, hl, ml, rank, true, arch)
		if f["won"]:
			wins += 1
		ttk_sum += float(f["ttk"])
		hero_dps_sum += float(f["hero_dps"])
		mob_dps_sum += float(f["mob_dps"])
		phys_sum += float(f["phys"])
		other_sum += float(f["other"])
		seed(9000 + s * 131 + hl * 7 + ml)
		ttd_sum += float(_run(cid, hl, ml, rank, false, arch)["ttd"])
	var gap := ml - hl
	var n := float(seeds)
	var ttk_t: float = Progression.ttk_target(cid, rank, arch, hl, ml, phys_sum / maxf(phys_sum + other_sum, 1.0))
	var ttd_t := -1.0
	if (rank == "dungeon_boss" and cid == "warden") or (rank != "dungeon_boss" and cid in DAMAGE_CLASSES):
		ttd_t = Progression.ttd_target(cid, rank, arch, hl, ml)
	var ttk := ttk_sum / n
	var ttd := ttd_sum / n
	return {"class": cid, "hero_level": hl, "mob_level": ml, "gap": gap, "rank": rank, "archetype": arch,
		"seeds": seeds, "win_rate": wins / n, "ttk_s": ttk, "ttk_target_s": ttk_t, "ttk_ratio": ttk / ttk_t,
		"ttd_s": ttd, "ttd_target_s": ttd_t, "ttd_ratio": ttd / ttd_t if ttd_t > 0.0 else -1.0,
		"hero_dps": hero_dps_sum / n, "mob_dps": mob_dps_sum / n}


## fight = true: the hero's bot fights until one of them dies. false: the hero stands idle (TTD).
func _run(cid: String, hl: int, ml: int, rank: String, fight: bool, arch: String) -> Dictionary:
	var w := SimWorld.new()
	w.visuals = false
	w.instant_spells = true
	add_child(w)
	var hero := Unit.new()
	hero.world = w
	hero.level = hl   # (before setup_class: _compute_stats uses it)
	hero.setup_class(cid, "Hero")
	hero.net_id = 0
	hero.is_player = false
	hero.position = Vector3.ZERO
	w._register(hero)
	w.player = hero
	var mob := Unit.new()
	mob.world = w
	mob.setup_mob("Foe", 0.0, 0.0, 0.9, Node3D.new(), 2.4, 1.2, ml, rank, arch)
	mob.net_id = 100
	mob.position = Vector3(0, 0, -3.0)
	mob.rotation.y = 0.0   # (faces +z... forward() is -z; turns to the hero on its first tick)
	w._register(mob)
	mob.brain = MobBrain.new(mob, w)
	mob.add_threat(hero, 1.0)
	# BotBrain reads world.boss everywhere: a stand-in that is never in the fight (alive, untargetable)
	var stand_in := Unit.new()
	stand_in.untargetable = true
	w.boss = stand_in
	if fight:
		hero.brain = SoloBrain.new(hero, w, mob)
	w.started = true
	w.countdown = 0.0
	w.combat_active = true
	var cap: float = TTD_CAP if not fight else clampf(3.0 * float(Progression.TTK[rank]) * pow(Progression.G, ml - hl), 90.0, 1500.0)
	var t := 0.0
	while t < cap and hero.alive and mob.alive:
		w.tick(STEP)
		t += STEP
	var dealt := mob.max_hp - maxf(mob.hp, 0.0)   # (damage that landed: no overkill)
	var taken := 0.0
	var tk: Dictionary = w.damage_taken.get(hero, {})
	for k in tk:
		taken += float(tk[k])
	var tt := maxf(t, STEP)
	var hero_dps := dealt / tt
	var out := {"won": not mob.alive, "hero_dps": hero_dps, "mob_dps": taken / tt,
		"ttk": t if not mob.alive else (mob.max_hp / hero_dps if hero_dps > 0.0 else 99999.0),
		"ttd": t, "phys": w.phys, "other": w.other}
	stand_in.free()
	w.free()
	return out


# ------------------------------------------------------------------ output

const COLS := ["class", "hero_level", "mob_level", "gap", "rank", "archetype", "seeds", "win_rate", "ttk_s",
	"ttk_target_s", "ttk_ratio", "ttd_s", "ttd_target_s", "ttd_ratio", "hero_dps", "mob_dps"]


func _write_csv(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path).get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("balance_sim: cannot write " + path)
		return
	f.store_line(",".join(COLS))
	for r in _rows:
		var vals: Array = []
		for c in COLS:
			var v = r[c]
			if v is float:
				vals.append("" if v < 0.0 else ("%.3f" % v if c.ends_with("ratio") or c == "win_rate" else "%.1f" % v))
			else:
				vals.append(str(v))
		f.store_line(",".join(vals))
	f.close()


func _summary() -> void:
	print("\n=== Cells outside +-20%% of target (%d cells, archetypes: %s) ===" % [_rows.size(), ", ".join(_archetypes)])
	var off: Array = []
	var seen := {}
	var measured := {}   # archetype -> measured ratio count
	for r in _rows:
		var key := "%s/%s/%d/%d/%s" % [r["archetype"], r["class"], r["hero_level"], r["mob_level"], r["rank"]]
		if seen.has(key):
			continue   # (L1 - 3 clamps to L1: the same cell as gap 0)
		seen[key] = true
		for m in ["ttk", "ttd"]:
			var ratio: float = r[m + "_ratio"]
			if ratio > 0.0:
				measured[r["archetype"]] = int(measured.get(r["archetype"], 0)) + 1
			if ratio > 0.0 and absf(ratio - 1.0) > 0.2:
				off.append({"r": r, "m": m, "ratio": ratio, "score": absf(log(ratio))})
	off.sort_custom(func(a, b): return a["score"] > b["score"])
	var total := 0
	for a in measured:
		total += int(measured[a])
	print("%d of %d measured ratios off target. By archetype:" % [off.size(), total])
	for a in _archetypes:
		var mine: Array = off.filter(func(o): return o["r"]["archetype"] == a)
		print("  %-10s %d of %d off" % [a, mine.size(), int(measured.get(a, 0))])
	for a in _archetypes:
		var mine: Array = off.filter(func(o): return o["r"]["archetype"] == a)
		print("\n-- %s: worst %d of %d off-target" % [a, mini(15, mine.size()), mine.size()])
		for i in mini(15, mine.size()):
			var o: Dictionary = mine[i]
			var r: Dictionary = o["r"]
			print("  %-11s L%-2d vs L%-2d %-12s %s %.2fx target (%.1f s vs %.1f s, win %d%%)" % [r["class"],
				r["hero_level"], r["mob_level"], r["rank"], o["m"].to_upper(), o["ratio"], r[o["m"] + "_s"],
				r[o["m"] + "_target_s"], int(r["win_rate"] * 100)])
	# Patterns: on-level (gap 0) TTK ratio per class x level, normal rank, and hero DPS vs D(L)
	for a in _archetypes:
		print("\n[%s] On-level, TTK ratio normal | elite | hero DPS vs elite / D(L)=350xP(L):" % a)
		var head := "  %-11s" % "class"
		for l in LEVELS:
			head += " %-15s" % ("L%d" % l)
		print(head)
		for cid in CLASSES:
			var line := "  %-11s" % cid
			for l in LEVELS:
				var r := _find(cid, l, l, "normal", a)
				var e := _find(cid, l, l, "elite", a)
				if r.is_empty() or e.is_empty():
					line += " %-15s" % "-"
					continue
				line += " %4.2f|%4.2f|%4.2f " % [r["ttk_ratio"], e["ttk_ratio"], e["hero_dps"] / (Progression.D20 * Progression.P(l))]
			print(line)
	for a in _archetypes:
		print("\n[%s] On-level TTD ratio (damage classes; warden on dungeon_boss), mean over levels:" % a)
		for cid in CLASSES:
			var line := "  %-11s" % cid
			for rank in RANKS:
				var acc := 0.0
				var n := 0
				for l in LEVELS:
					var r := _find(cid, l, l, rank, a)
					if not r.is_empty() and float(r["ttd_ratio"]) > 0.0:
						acc += float(r["ttd_ratio"])
						n += 1
				line += "  %s %s" % [rank, ("%.2f" % (acc / n)) if n > 0 else "-"]
			print(line)
	for a in _archetypes:
		print("\n[%s] Win rate on-level per rank (mean over levels):" % a)
		for cid in CLASSES:
			var line := "  %-11s" % cid
			for rank in RANKS:
				var acc := 0.0
				var n := 0
				for l in LEVELS:
					var r := _find(cid, l, l, rank, a)
					if not r.is_empty():
						acc += float(r["win_rate"])
						n += 1
				line += "  %s %3d%%" % [rank, int(acc / maxf(n, 1) * 100)]
			print(line)


func _find(cid: String, hl: int, ml: int, rank: String, arch: String) -> Dictionary:
	for r in _rows:
		if r["archetype"] == arch and r["class"] == cid and r["hero_level"] == hl and r["mob_level"] == ml and r["rank"] == rank:
			return r
	return {}


func _parse_args() -> Dictionary:
	var out := {}
	for s in OS.get_cmdline_user_args():
		if s.begins_with("--"):
			var kv := s.substr(2).split("=", true, 1)
			out[kv[0]] = kv[1] if kv.size() > 1 else "true"
	return out


func _list(args: Dictionary, key: String, def: Array) -> Array:
	if not args.has(key):
		return def
	return Array(String(args[key]).split(","))
