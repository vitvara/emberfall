class_name Unit
extends Node3D
## Any combatant: player, bot, boss or add.
## Holds stats, resources, auras, cooldowns, casting and (for enemies) a threat table.
## All logic is driven by RaidWorld.tick() so the fight can also run headless.

var world  # RaidWorld
var brain = null  # object with tick(delta)
var model: Node3D
var nameplate: Label3D
var _bar_bg: Sprite3D       # hostile units: a small health bar under the nameplate (made by _refresh_bar)
var _bar_fill: Sprite3D
var _bar_pct := -1.0
var selected := false       # the player's clicked unit: plate and bar are highlighted (set_selected)

# Identity
var unit_name := ""
var class_id := ""
var rank := "normal"       # mobs: normal / elite / miniboss / dungeon_boss (Progression.mob)
var archetype := "balanced"  # mobs: balanced / swarm / brute / caster
var mob_hit := 0.0         # mobs with a level: pre-armour damage per swing (Progression.mob); 0 = legacy mob
var mob_swing := 2.0       # mobs with a level: seconds per swing
var level := 20            # hero level (Progression): stats scale by P(level); 20 = today's class line
var role := ""
var team := "party"
var is_player := false
var appearance := {}       # heroes: {race, sex} (Races); {} = the local player's (Races.player) or the class look
var is_boss := false
var resource_type := "none"
var color := Color.WHITE
var radius := 0.5
var chest_height := 1.25
var ability_ids: Array = []
var _plate_gap := 999999   # nameplate cache: last level gap / rank drawn (see _refresh_plate)
var _plate_rank := ""
const PLATE_GREY := Color(0.6, 0.6, 0.6)
const PLATE_GREEN := Color(0.4, 0.9, 0.4)
const PLATE_YELLOW := Color(1.0, 0.92, 0.3)
const PLATE_ORANGE := Color(1.0, 0.6, 0.2)
const PLATE_RED := Color(1.0, 0.25, 0.25)

# Stats (see DESIGN.md §2)
var base_stats := {}
var max_hp_base := 1.0
var max_hp := 1.0
var hp := 1.0
var resource := 0.0
var max_resource := 0.0
var combo := 0
var armor := 0.0
var attack_power := 0.0
var spell_power := 0.0
var crit_phys := 0.0
var crit_spell := 0.0
var dodge := 0.0
var mana_regen := 0.0
var base_haste := 0.0
var threat_mult := 1.0
var auto_attack := {}
var auto_proc := {}  # {aura, chance}: auto-attacks can grant this aura (Arms: Sudden Death)

# State
var alive := true
var untargetable := false
var in_combat := false
var auras: Array = []
var cooldowns := {}
var gcd_remaining := 0.0
var gcd_total := 1.5
var casting := {}
var target: Unit = null
var threat := {}
var forced_target: Unit = null   # taunt: who the monster is locked onto...
var forced_target_time := 0.0    # ...and for how much longer
var damage_by := {}              # monsters: party member -> damage they have dealt to it
var auto_timer := 0.0
var moved_this_tick := false
var crit_streak := 0
var vy := 0.0
var grounded := true
var flying := false   # (dev: the debug orb flies free: no ground, no walk limits)
# Networking
var net_id := -1
var owner_peer := 0        # 0 = bot / AI
var net_pos := Vector3.ZERO
var net_rot := 0.0
var net_from := Vector3.ZERO  # where the replica stood when the last snapshot arrived...
var net_rot_from := 0.0
var net_lerp := 1.0           # ...and how far (0..1) it has walked toward net_pos since
var net_dashing := false
var dash := {}  # {from, to, t, dur, height, on_land}

## Aggro: a taunt locks a monster onto the taunter for TAUNT_HOLD seconds. With no taunt holding it,
## a monster goes for whoever has dealt it the most damage, so the tank has to keep taunting.
const TAUNT_HOLD := 20.0
const GRAVITY := 22.0
const JUMP_SPEED := 7.5


# ------------------------------------------------------------------ setup

func setup_class(cid: String, display_name: String) -> void:
	var c: Dictionary = GameData.CLASSES[cid]
	class_id = cid
	unit_name = display_name
	role = c["role"]
	resource_type = c["resource"]
	color = c["color"]
	base_stats = c["stats"]
	threat_mult = c["threat_mult"]
	auto_attack = c["auto_attack"]
	auto_proc = c.get("auto_proc", {})
	ability_ids = c["abilities"]
	radius = 0.45
	_compute_stats()
	max_hp = max_hp_base
	hp = max_hp
	if is_player:
		Wardrobe.player_unit = self    # (C3.3: gear changes call refresh_gear)
	match resource_type:
		"mana":
			resource = max_resource
		"energy":
			max_resource = 100.0
			resource = 100.0
		"rage":
			max_resource = 100.0
			resource = 0.0
	var hero: Dictionary = appearance if not appearance.is_empty() else (Races.player if is_player else {})
	# (the player: what they wear, even nothing; others: their class's starter outfit, as pieces aren't synced)
	var worn: Dictionary = Wardrobe.look() if is_player and (not hero.is_empty() or Wardrobe.dressed()) else {}
	model = Models.make_hero(cid, color, worn, hero)
	add_child(model)
	_make_nameplate(1.25 + 1.0)


func setup_mob(display_name: String, hp_value: float, armor_value: float, body_radius: float,
		mob_model: Node3D, plate_height: float, chest := 1.2,
		mob_level := 0, mob_rank := "normal", mob_archetype := "balanced") -> void:
	# mob_level 0 (default) = legacy: hp_value/armor_value as passed, level stays 20. mob_level > 0: level, rank
	# and archetype set the numbers from Progression.mob (hp, hit, swing, armor); hp_value/armor_value ignored.
	if mob_level > 0:
		var m: Dictionary = Progression.mob(mob_level, mob_rank, mob_archetype)
		level = mob_level
		rank = mob_rank
		archetype = mob_archetype
		hp_value = float(m["hp"])
		armor_value = float(m["armor"])
		mob_hit = float(m["hit"])
		mob_swing = float(m["swing"])
	chest_height = chest
	unit_name = display_name
	team = "enemy"
	role = "enemy"
	max_hp_base = hp_value
	max_hp = hp_value
	hp = hp_value
	armor = armor_value
	radius = body_radius
	color = Color(1.0, 0.35, 0.25)
	model = mob_model
	add_child(model)
	if model is CreatureRig:   # (creatures: the tag sits just above the real head, whatever the scale)
		var top := _model_top(model)
		plate_height = top + 0.45
		# H10: hits, clicks and reach follow the body, not the caller's generic radius (a 0.55 m rat had 0.9 m)
		radius = (model as CreatureRig).foot_r
		chest_height = minf(chest_height, top * 0.6)
	_make_nameplate(plate_height)


func _compute_stats() -> void:
	# Level 20 is the class line as it is. Gear is not wired yet, so the hero is taken as wearing a full
	# on-level rare set: that is exactly Progression.reference_stats (= hero_stats with that set).
	var s: Dictionary = Progression.reference_stats(class_id, level) if class_id != "" else base_stats
	if class_id != "" and is_player and HeroProgress.active:   # (C3.3: the offline hero's real gear)
		s = Progression.hero_stats(class_id, level, Wardrobe.worn_items())
	# C2.6: the flat 200 HP and the agi/int -> crit/dodge ratings follow P(level) too (as WoW's rating
	# conversion), so a hero is the same fighter at every level; level 20 unchanged.
	var p := Progression.P(level) if class_id != "" else 1.0
	max_hp_base = 200.0 * p + float(s["sta"]) * 10.0
	attack_power = float(s["str"]) * 2.0 + float(s["agi"])
	spell_power = float(s["int"])
	crit_phys = float(s["crit"]) + float(s["agi"]) / p * 0.05
	crit_spell = float(s["crit"]) + float(s["int"]) / p * 0.03
	dodge = float(s["agi"]) / p * 0.04
	mana_regen = float(s["spi"]) * 0.2
	armor = float(s["armor"])
	base_haste = float(s["haste"])
	if resource_type == "mana":
		max_resource = float(s["int"]) * 15.0


## Gear changed (equip/unequip, load): recompute the stats from what is worn; HP and resource keep their share.
func refresh_gear() -> void:
	if class_id == "" or not alive:
		return
	var hp_frac := hp / maxf(max_hp, 1.0)
	var res_frac := resource / maxf(max_resource, 1.0)
	_compute_stats()
	max_hp = max_hp_base
	hp = maxf(1.0, max_hp * hp_frac)
	if resource_type == "mana":
		resource = max_resource * res_frac


## Top of a model's meshes (rest pose) in this unit's space: the merged AABB of every MeshInstance3D below it.
func _model_top(root: Node3D) -> float:
	var top := 0.0
	var stack: Array = [[root, root.transform]]
	while not stack.is_empty():
		var e: Array = stack.pop_back()
		var n: Node = e[0]
		var xf: Transform3D = e[1]
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			top = maxf(top, (xf * (n as MeshInstance3D).get_aabb()).end.y)
		for ch in n.get_children():
			if ch is Node3D:
				stack.append([ch, xf * (ch as Node3D).transform])
	return top


func _make_nameplate(height: float) -> void:
	nameplate = Label3D.new()
	nameplate.text = unit_name
	nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	nameplate.no_depth_test = true
	nameplate.fixed_size = true
	nameplate.pixel_size = 0.0009
	nameplate.font_size = 22
	nameplate.outline_size = 6
	nameplate.modulate = color if team == "party" else Color(1, 0.4, 0.3)
	add_to_group("units")
	nameplate.position = Vector3(0, height, 0)
	nameplate.visibility_range_end = 70.0   # (drawn through walls, so don't show names from across the map)
	add_child(nameplate)
	_refresh_plate.call_deferred(true)   # (deferred: callers set team after setup_mob, e.g. village NPCs)


# Hostile plates only: "Name  [level]" + rank marker, coloured by the level gap to the player (GEAR_PROGRESSION §8 P2).
# Cheap: rebuilds the text only when the gap or rank changes (the gap moves when the player levels up).
func _refresh_plate(force := false) -> void:
	if nameplate == null:
		return
	if team != "enemy":
		# A unit made as a mob and then turned friendly (village NPCs, party): drop the level tag once
		if _plate_gap != 999999:
			_plate_gap = 999999
			nameplate.text = unit_name
			if nameplate.modulate in [PLATE_GREY, PLATE_GREEN, PLATE_YELLOW, PLATE_ORANGE, PLATE_RED]:
				nameplate.modulate = Color(1, 0.4, 0.3)   # (the old plate colour; NPC code sets its own after)
		return
	var p = world.player if world != null else null
	var gap: int = level - (int(p.level) if p != null else level)
	if not force and gap == _plate_gap and rank == _plate_rank:
		return
	_plate_gap = gap
	_plate_rank = rank
	var marker := ""
	if rank == "elite":
		marker = "+"
	elif rank == "miniboss" or rank == "dungeon_boss":
		marker = "??" if gap >= 10 else "+"
	nameplate.text = "%s  [%d]%s" % [unit_name, level, marker]
	if gap <= -5:
		nameplate.modulate = PLATE_GREY
	elif gap <= -3:
		nameplate.modulate = PLATE_GREEN   # -4 falls here: not grey (-5 or lower), not yet -3 (doc gives no -4 band)
	elif gap <= 2:
		nameplate.modulate = PLATE_YELLOW
	elif gap <= 4:
		nameplate.modulate = PLATE_ORANGE
	else:
		nameplate.modulate = PLATE_RED


## Highlight (or not) as the clicked unit: a warm gold outline on the plate, a gold frame round the health bar.
func set_selected(on: bool) -> void:
	selected = on
	if nameplate != null:
		nameplate.outline_modulate = Color(0.95, 0.72, 0.25, 1.0) if on else Color(0, 0, 0, 1)
		nameplate.outline_size = 12 if on else 6
	if _bar_bg != null:
		_bar_bg.modulate = Color(1.0, 0.8, 0.35, 1.0) if on else Color.WHITE


const BAR_W := 100           # health bar fill, in plate pixels (the plate's pixel_size, fixed on screen)
const BAR_H := 8
static var _bar_tex: ImageTexture


## Hostile units: a small, minimal health bar under the name (a dark 1 px frame round a red fill that shrinks
## from the right). Hidden for the dead and for friendly units; redrawn only when the health changes.
func _refresh_bar() -> void:
	if nameplate == null:
		return
	var show := alive and team == "enemy"
	if _bar_bg == null:
		if not show:
			return
		if _bar_tex == null:
			var img := Image.create(BAR_W + 2, BAR_H + 2, false, Image.FORMAT_RGBA8)
			img.fill(Color.WHITE)
			_bar_tex = ImageTexture.create_from_image(img)
		_bar_bg = _bar_sprite(Color(0.05, 0.03, 0.02, 0.75), 0, Rect2(0, 0, BAR_W + 2, BAR_H + 2))
		_bar_fill = _bar_sprite(Color(0.78, 0.16, 0.1), 1, Rect2(1, 1, BAR_W, BAR_H))
		_bar_fill.offset.x += 1.0
		_bar_fill.offset.y += 1.0
		if selected:
			_bar_bg.modulate = Color(1.0, 0.8, 0.35, 1.0)
	_bar_bg.visible = show
	_bar_fill.visible = show
	var pct := clampf(hp_pct(), 0.0, 1.0)
	if show and pct != _bar_pct:
		_bar_pct = pct
		_bar_fill.region_rect.size.x = maxf(1.0, round(BAR_W * pct))
		_bar_fill.visible = pct > 0.0


func _bar_sprite(col: Color, prio: int, region: Rect2) -> Sprite3D:
	var sp := Sprite3D.new()
	sp.texture = _bar_tex
	sp.region_enabled = true
	sp.region_rect = region
	sp.centered = false
	sp.offset = Vector2(-(BAR_W + 2) * 0.5, -(BAR_H + 2) - 26.0)   # (under the name's text, left-anchored)
	sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sp.no_depth_test = true
	sp.fixed_size = true
	sp.shaded = false
	sp.pixel_size = nameplate.pixel_size
	sp.modulate = col
	sp.render_priority = 10 + prio
	sp.visibility_range_end = nameplate.visibility_range_end
	nameplate.add_child(sp)
	return sp


# ------------------------------------------------------------------ queries

func hp_pct() -> float:
	return hp / max_hp if max_hp > 0.0 else 0.0


func resource_pct() -> float:
	return resource / max_resource if max_resource > 0.0 else 0.0


func flat_pos() -> Vector3:
	return Vector3(position.x, 0.0, position.z)


func forward() -> Vector3:
	return Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))


func right() -> Vector3:
	return Vector3(cos(rotation.y), 0.0, -sin(rotation.y))


func distance_to_unit(o: Unit) -> float:
	return maxf(0.0, flat_pos().distance_to(o.flat_pos()) - radius - o.radius)


func in_range(o: Unit, r: float) -> bool:
	if r <= 0.0:
		return true
	return distance_to_unit(o) <= r


func is_casting() -> bool:
	return not casting.is_empty()


func cooldown_left(aid: String) -> float:
	return cooldowns.get(aid, 0.0)


func find_aura(aura_id: String, caster: Unit = null) -> Dictionary:
	for a in auras:
		if a["id"] == aura_id and (caster == null or a["caster"] == caster):
			return a
	return {}


func has_aura(aura_id: String, caster: Unit = null) -> bool:
	return not find_aura(aura_id, caster).is_empty()


func get_mod(key: String) -> float:
	var m := 1.0
	for a in auras:
		var mods: Dictionary = a["def"].get("mods", {})
		if mods.has(key):
			m *= float(mods[key])
	return m


func get_haste() -> float:
	var h := base_haste
	for a in auras:
		var mods: Dictionary = a["def"].get("mods", {})
		h += float(mods.get("haste", 0.0))
	return h


func haste_div() -> float:
	return 1.0 + get_haste() / 100.0


func fire_taken_bonus() -> float:
	var b := 0.0
	for a in auras:
		var sm: Dictionary = a["def"].get("stack_mods", {})
		b += float(sm.get("fire_taken", 0.0)) * float(a["stacks"])
	return b


func total_absorb() -> float:
	var t := 0.0
	for a in auras:
		t += float(a.get("absorb", 0.0))
	return t


# ------------------------------------------------------------------ tick

func tick(delta: float) -> void:
	_refresh_bar()
	if not alive:
		return
	_refresh_plate()
	for k in cooldowns.keys():
		cooldowns[k] = maxf(0.0, float(cooldowns[k]) - delta)
	gcd_remaining = maxf(0.0, gcd_remaining - delta)
	forced_target_time -= delta
	_tick_auras(delta)
	if not alive:
		return
	if flying:
		pass
	elif not dash.is_empty():
		_tick_dash(delta)
	else:
		tick_jump(delta)
		if grounded and world.terrain_ground:
			position.y = world.ground_y(position.x, position.z)   # (walking over the hills)
	_tick_resource(delta)
	_tick_cast(delta)
	_tick_auto_attack(delta)
	moved_this_tick = false


func _tick_auras(delta: float) -> void:
	var i := auras.size() - 1
	while i >= 0:
		if i >= auras.size():
			i -= 1
			continue
		var a: Dictionary = auras[i]
		var def: Dictionary = a["def"]
		a["remaining"] = float(a["remaining"]) - delta
		if def.has("tick"):
			a["tick_timer"] = float(a["tick_timer"]) - delta
			if float(a["tick_timer"]) <= 0.0:
				a["tick_timer"] = float(a["tick_timer"]) + float(def["tick"])
				_aura_tick(a)
				if not alive:
					return
		var expired: bool = float(a["remaining"]) <= 0.0
		if def.has("absorb") and float(a["absorb"]) <= 0.0:
			expired = true
		if expired and i < auras.size() and is_same(auras[i], a):
			auras.remove_at(i)
			_refresh_max_hp()
		i -= 1


func _aura_tick(a: Dictionary) -> void:
	var e: Dictionary = a["def"]["tick_effect"]
	var c = a["caster"]
	if c == null or not is_instance_valid(c):
		a["remaining"] = 0.0   # its caster is gone (e.g. the hero was swapped): the aura fades
		return
	var caster: Unit = c
	if e["type"] == "heal":
		var r: Array = caster.roll(e["base"], e["coef"], "holy", true)
		receive_heal(r[0], caster, a["def"]["name"], r[1])
	elif e["type"] == "heal_pct":
		receive_heal(max_hp * float(e["pct"]), caster, a["def"]["name"])
	elif e["type"] == "aoe_damage":
		# Whirling attacks: hit every enemy around the bearer
		for en in world.enemies_alive():
			if flat_pos().distance_to(en.flat_pos()) - en.radius <= float(e["radius"]):
				var r3: Array = caster.roll(e["base"], e["coef"], e["school"], false)
				en.take_damage(r3[0], e["school"], caster, a["def"]["name"], r3[1])
		world.on_aura_pulse(self, a["id"], float(e["radius"]))
	else:
		var r2: Array = caster.roll(e["base"], e["coef"], e["school"], false)
		take_damage(r2[0], e["school"], caster, a["def"]["name"], r2[1])


## Resource cost of an ability for this unit. Mana pools scale with P(level) (stats), so mana costs
## do too; rage/energy pools are fixed 100 and keep flat costs. P(20) = 1 -> unchanged at the cap.
func ability_cost(ab: Dictionary) -> float:
	var c := float(ab["cost"])
	if resource_type == "mana":
		c *= Progression.P(level)
	return c


func _tick_resource(delta: float) -> void:
	match resource_type:
		"mana":
			resource = minf(max_resource, resource + mana_regen * delta)
		"energy":
			resource = minf(max_resource, resource + 10.0 * delta)
		"rage":
			if not world.combat_active:
				resource = maxf(0.0, resource - 3.0 * delta)


func _tick_cast(delta: float) -> void:
	if casting.is_empty():
		return
	if moved_this_tick and not casting.get("moving", false):
		world.on_cast_cancelled(self, casting["name"])
		casting = {}
		return
	casting["remaining"] = float(casting["remaining"]) - delta
	if float(casting["remaining"]) > 0.0:
		return
	var c := casting
	casting = {}
	var aid: String = c.get("ability_id", "")
	if aid != "":
		var ab: Dictionary = GameData.ABILITIES[aid]
		if resource >= ability_cost(ab):
			_execute(aid, c["target"], c.get("point"))
	else:
		var cb: Callable = c.get("on_complete", Callable())
		if cb.is_valid():
			cb.call()


func _tick_auto_attack(delta: float) -> void:
	if auto_attack.is_empty() or not world.combat_active:
		return
	auto_timer -= delta
	if auto_timer > 0.0:
		return
	if target != null and target.alive and target.team != team and not target.untargetable \
			and in_range(target, GameData.MELEE_RANGE):
		auto_timer = float(auto_attack["interval"]) / haste_div()
		var r: Array = roll(auto_attack["base"], auto_attack["coef"], "physical", false)
		world.on_auto_attack(self, target)
		target.take_damage(r[0], "physical", self, "Attack", r[1])
		if not auto_proc.is_empty() and randf() < float(auto_proc["chance"]):
			add_aura(auto_proc["aura"], self)
	else:
		auto_timer = 0.2


# ------------------------------------------------------------------ abilities

func resolve_target(aid: String, tgt: Unit) -> Unit:
	var ab: Dictionary = GameData.ABILITIES[aid]
	match ab["target"]:
		"enemy":
			if tgt != null and tgt.team != team:
				return tgt
			return null
		"ally":
			if tgt != null and tgt.team == team and tgt.alive:
				return tgt
			return self
		"dead_ally":
			if tgt != null and tgt.team == team and not tgt.alive:
				return tgt
			return null
	return self


func is_dashing() -> bool:
	return not dash.is_empty()


## Returns "" if the ability can be used, otherwise a reason string.
## `point` is the ground target for "ground" abilities.
func can_use(aid: String, tgt: Unit, point = null) -> String:
	if not alive:
		return "You are dead"
	var ab: Dictionary = GameData.ABILITIES[aid]
	if level < GameData.ability_level(class_id, aid):
		return "Needs level %d" % GameData.ability_level(class_id, aid)
	if is_dashing():
		return "Busy"
	if is_casting():
		return "Already casting"
	if cooldown_left(aid) > 0.0:
		return "Not ready yet"
	if ab["gcd"] and gcd_remaining > 0.0:
		return "GCD"
	if resource < ability_cost(ab):
		return "Not enough " + resource_type
	if ab.get("needs_combo", false) and combo <= 0:
		return "No combo points"
	if float(ab["cast"]) > 0.0 and moved_this_tick and not ab.get("moving", false):
		return "Can't do that while moving"
	var t := resolve_target(aid, tgt)
	match ab["target"]:
		"enemy":
			if t == null or not t.alive:
				return "No enemy target"
			if t.untargetable:
				return "Target is immune"
			if ab.has("below_pct") and t.hp_pct() >= float(ab["below_pct"]) \
					and not (ab.has("proc_aura") and has_aura(ab["proc_aura"])):
				return "Target must be below %d%% health" % int(float(ab["below_pct"]) * 100)
			if ab.has("min_range") and distance_to_unit(t) < float(ab["min_range"]):
				return "Too close"
		"dead_ally":
			if t == null:
				return "Target a dead party member"
		"ground":
			if point == null:
				return "Choose a spot"
			var pt: Vector3 = point
			if flat_pos().distance_to(Vector3(pt.x, 0, pt.z)) > float(ab["range"]) + 0.5:
				return "Out of range"
	if ab["target"] in ["enemy", "ally", "dead_ally"]:
		if t != self and not in_range(t, ab["range"]):
			return "Out of range"
	return ""


func use_ability(aid: String, tgt: Unit, point = null) -> String:
	var err := can_use(aid, tgt, point)
	if err != "":
		return err
	var ab: Dictionary = GameData.ABILITIES[aid]
	var t := resolve_target(aid, tgt)
	# A proc that let us ignore the health requirement is used up
	if ab.has("proc_aura") and ab.has("below_pct") and t != null and t.hp_pct() >= float(ab["below_pct"]):
		remove_aura(ab["proc_aura"])
	var cast_time: float = ab["cast"]
	if ab["gcd"]:
		var g: float = GameData.ENERGY_GCD if resource_type == "energy" else GameData.BASE_GCD
		gcd_total = maxf(0.75, g / haste_div())
		gcd_remaining = gcd_total
	if cast_time > 0.0:
		var total := cast_time / haste_div()
		casting = {"name": ab["name"], "ability_id": aid, "target": t, "point": point, "remaining": total,
			"total": total, "interruptible": true, "moving": ab.get("moving", false)}
		face_toward(t)
	else:
		_execute(aid, t, point)
	return ""


func _execute(aid: String, t: Unit, point = null) -> void:
	var ab: Dictionary = GameData.ABILITIES[aid]
	match ab["target"]:
		"enemy", "ally":
			if t == null or not t.alive:
				return
		"dead_ally":
			if t == null or t.alive:
				return
	resource -= ability_cost(ab)
	if float(ab["cd"]) > 0.0:
		cooldowns[aid] = float(ab["cd"])
	if point != null:
		face_point(point)
	else:
		face_toward(t)
	var land := func(): _apply_effects(ab, t, point)
	if point != null and SkillFx.has_ground_projectile(aid) and not world.instant_spells:
		# Thrown at a spot (Poison Bomb): the effect starts where it lands.
		world.on_ground_projectile(self, point, aid)
		if world.visuals:
			SkillFx.launch_ground(world, self, point, aid, land)
		else:
			world.get_tree().create_timer(SkillFx.ground_flight_time(self, point)).timeout.connect(land)
	elif SkillFx.has_projectile(aid) and t != null and t != self and not world.instant_spells:
		# Spell damage lands when the missile arrives.
		world.on_projectile(self, t, aid)
		if world.visuals:
			SkillFx.launch(world, self, t, aid, land)
		else:
			world.get_tree().create_timer(SkillFx.flight_time(self, t, aid)).timeout.connect(land)
	else:
		land.call()
	world.on_ability_used(self, aid, t, point)


func _apply_effects(ab: Dictionary, t: Unit, point = null) -> void:
	if (ab["target"] == "enemy" or ab["target"] == "ally") and (t == null or not t.alive):
		return
	for e in ab["effects"]:
		_apply_effect(e, t, ab, point)


func _apply_effect(e: Dictionary, t: Unit, ab: Dictionary, point = null) -> void:
	match e["type"]:
		"damage":
			var r: Array = roll(e["base"], e["coef"], e["school"], false)
			t.take_damage(r[0], e["school"], self, ab["name"], r[1], e.get("threat", 1.0))
		"heal":
			var r: Array = roll(e["base"], e["coef"], "holy", true)
			t.receive_heal(r[0], self, ab["name"], r[1])
		"aura":
			match e["on"]:
				"self":
					add_aura(e["aura"], self)
				"target":
					if t.alive:
						t.add_aura(e["aura"], self)
				"party":
					for u in world.party_alive():
						u.add_aura(e["aura"], self)
		"cone_damage":
			for en in world.enemies_alive():
				var to: Vector3 = en.flat_pos() - flat_pos()
				var d := to.length()
				if d - en.radius > float(e["length"]):
					continue
				if d > en.radius + 0.5 and rad_to_deg(forward().angle_to(to / d)) > float(e["half_angle"]):
					continue
				var r: Array = roll(e["base"], e["coef"], e["school"], false)
				en.take_damage(r[0], e["school"], self, ab["name"], r[1], e.get("threat", 1.0))
				if e.has("aura") and en.alive:
					en.add_aura(e["aura"], self)
		"taunt":
			t.taunted_by(self)
		"resource":
			add_resource(float(e["amount"]))
		"combo":
			var gain := int(e["amount"])
			if randf() < float(e.get("bonus_chance", 0.0)):
				gain += 1
			combo = mini(5, combo + gain)
		"finisher":
			var pts := combo
			combo = 0
			var r: Array = roll(float(e["base"]) * pts, float(e["coef"]) * pts, e["school"], false)
			t.take_damage(r[0], e["school"], self, ab["name"], r[1])
		"finisher_aura":
			var pts2 := combo
			combo = 0
			add_aura(e["aura"], self, float(e["base_dur"]) + float(e["per_point"]) * pts2)
		"interrupt":
			t.interrupt(self)
		"blink":
			var from := position
			position = world.clamp_to_arena(position + forward() * float(e["distance"]))
			world.on_blink(self, from, position)
		"threat_drop":
			for en in world.units:
				if en.team != team and en.threat.has(self):
					en.threat[self] = float(en.threat[self]) * float(e["keep"])
				if en.team != team and en.damage_by.has(self):
					en.damage_by[self] = float(en.damage_by[self]) * float(e["keep"])
		"revive":
			t.revive(float(e["pct"]), self)
		"charge":
			var away := flat_pos() - t.flat_pos()
			if away.length() < 0.1:
				away = Vector3(0, 0, 1)
			var dest := t.flat_pos() + away.normalized() * (t.radius + radius + 1.0)
			start_dash(dest, 0.0, 30.0, func(): world.on_dash_landed(self, "charge", 2.0))
		"leap":
			var pt: Vector3 = point
			var land := func():
				for en in world.enemies_alive():
					if flat_pos().distance_to(en.flat_pos()) - en.radius <= float(ab.get("radius", 8.0)):
						var r: Array = roll(e["base"], e["coef"], e["school"], false)
						en.take_damage(r[0], e["school"], self, ab["name"], r[1], e.get("threat", 1.0))
				world.on_dash_landed(self, "leap", float(ab.get("radius", 8.0)))
			start_dash(world.clamp_to_arena(Vector3(pt.x, 0, pt.z)), 5.0, 22.0, land)
		"zone":
			var z := GroundZone.new().setup(world, self, e, ab["name"], float(ab.get("radius", 8.0)), point)
			world.add_zone(z)


## Rolls base + coef × power with variance, crit and damage mods. Returns [amount, crit].
func roll(base, coef, school: String, is_heal: bool) -> Array:
	var power: float = attack_power if (school == "physical" or school == "bleed") else spell_power
	var amt: float = (float(base) * Progression.P(level) + float(coef) * power) * randf_range(0.95, 1.05)
	var chance: float = crit_phys if (school == "physical" or school == "bleed") else crit_spell
	var crit := randf() * 100.0 < chance
	if crit:
		amt *= 1.5 if is_heal else 2.0
	if not is_heal:
		amt *= get_mod("damage_done")
	return [amt, crit]


# ------------------------------------------------------------------ receiving

func take_damage(amount: float, school: String, source: Unit, label: String, crit := false,
		threat_factor := 1.0, can_dodge := false) -> float:
	if not alive or untargetable:
		return 0.0
	if can_dodge and randf() * 100.0 < dodge:
		world.on_dodge(self, source)
		return 0.0
	var amt := amount
	if school == "physical":
		# G5: the armour constant follows the attacker's level (no source: our own level)
		amt *= 1.0 - Progression.mitigation(armor, float(source.level if source != null else level))
	if school == "fire":
		amt *= 1.0 + fire_taken_bonus()
	amt *= get_mod("damage_taken")
	var absorbed := 0.0
	for a in auras:
		if a.has("absorb") and float(a["absorb"]) > 0.0 and amt > 0.0:
			var soak := minf(float(a["absorb"]), amt)
			a["absorb"] = float(a["absorb"]) - soak
			amt -= soak
			absorbed += soak
	hp -= amt
	in_combat = true
	world.start_combat()
	if resource_type == "rage":
		add_resource((amt + absorbed) / 20.0 / Progression.P(level))
	if source != null and source != self:
		if source.resource_type == "rage":
			source.add_resource(amt / 30.0 / Progression.P(source.level))
		if team == "enemy" and source.team == "party":
			add_threat(source, (amt + absorbed) * threat_factor * source.threat_mult)
			damage_by[source] = float(damage_by.get(source, 0.0)) + amt + absorbed
	world.on_damage(self, source, amt, absorbed, crit, label, school)
	if hp <= 0.0:
		die()
	return amt


func receive_heal(amount: float, source: Unit, label: String, crit := false) -> void:
	if not alive:
		return
	var eff := minf(amount, max_hp - hp)
	hp += eff
	world.on_heal(self, source, eff, amount - eff, crit, label)
	if source != null:
		world.add_heal_threat(source, eff)


func add_resource(amount: float) -> void:
	if max_resource > 0.0:
		resource = clampf(resource + amount, 0.0, max_resource)


func add_aura(aura_id: String, caster: Unit, duration_override := -1.0) -> void:
	if not alive:
		return
	var def: Dictionary = GameData.AURAS[aura_id]
	var per_caster: bool = def.has("tick")
	var a := find_aura(aura_id, caster if per_caster else null)
	if a.is_empty():
		a = {"id": aura_id, "def": def, "remaining": def["duration"], "stacks": 1,
			"tick_timer": def.get("tick", 0.0), "caster": caster, "absorb": 0.0}
		auras.append(a)
	else:
		a["remaining"] = def["duration"]
		a["stacks"] = mini(int(a["stacks"]) + 1, int(def.get("max_stacks", 1)))
	if duration_override > 0.0:
		a["remaining"] = duration_override
	if def.has("absorb"):
		var ab: Dictionary = def["absorb"]
		a["absorb"] = float(ab["base"]) * Progression.P(caster.level) + float(ab["coef"]) * caster.spell_power
	_refresh_max_hp()
	if def.has("apply_heal_pct"):
		receive_heal(max_hp * float(def["apply_heal_pct"]), caster, def["name"])


func remove_aura(aura_id: String) -> void:
	for i in range(auras.size() - 1, -1, -1):
		if auras[i]["id"] == aura_id:
			auras.remove_at(i)
	_refresh_max_hp()


func _refresh_max_hp() -> void:
	var old := max_hp
	max_hp = max_hp_base * get_mod("max_hp")
	if max_hp > old:
		hp += max_hp - old
	hp = minf(hp, max_hp)


func interrupt(source: Unit) -> bool:
	if casting.is_empty() or not casting.get("interruptible", false):
		return false
	world.on_interrupted(self, source, casting["name"])
	casting = {}
	return true


func die() -> void:
	alive = false
	hp = 0.0
	casting = {}
	auras.clear()
	vy = 0.0
	if nameplate:
		nameplate.modulate = Color(0.5, 0.5, 0.5)
	world.on_unit_died(self)


# ------------------------------------------------------------------ threat

func add_threat(src: Unit, amount: float) -> void:
	threat[src] = float(threat.get(src, 0.0)) + amount


func top_threat_value() -> float:
	var best := 0.0
	for u in threat:
		if u.alive:
			best = maxf(best, float(threat[u]))
	return best


func taunted_by(src: Unit) -> void:
	if team != "enemy":
		return
	threat[src] = top_threat_value() * 1.1 + 100.0
	forced_target = src
	forced_target_time = TAUNT_HOLD
	target = src
	in_combat = true
	world.start_combat()


## Who the monster attacks: the taunter while a taunt holds, else its top damage dealer
## (staying on the current target unless someone has dealt 10% more), else the threat table
## (whelps start with a little threat on a random hero before anyone hits them).
func get_threat_target() -> Unit:
	if is_taunted():
		return forced_target
	var top: Unit = null
	var top_v := 0.0
	for u in damage_by:
		if u.alive and float(damage_by[u]) > top_v:
			top = u
			top_v = float(damage_by[u])
	if top != null:
		if target != null and target.alive and damage_by.has(target) and top_v <= float(damage_by[target]) * 1.1:
			return target
		return top
	var best: Unit = null
	var best_v := -1.0
	for u in threat:
		if u.alive and float(threat[u]) > best_v:
			best = u
			best_v = float(threat[u])
	if target != null and target.alive and threat.has(target):
		if best_v <= float(threat[target]) * 1.1:
			return target
	return best


func is_taunted() -> bool:
	return forced_target_time > 0.0 and forced_target != null and forced_target.alive


func top_damage_value() -> float:
	var best := 0.0
	for u in damage_by:
		if u.alive:
			best = maxf(best, float(damage_by[u]))
	return best


# ------------------------------------------------------------------ movement

func face_toward(t: Unit) -> void:
	if t == null or t == self:
		return
	var d := t.flat_pos() - flat_pos()
	if d.length() > 0.01:
		rotation.y = atan2(-d.x, -d.z)


func turn_toward(t: Unit, delta: float, speed: float) -> void:
	if t == null:
		return
	var d := t.flat_pos() - flat_pos()
	if d.length() > 0.01:
		rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), clampf(speed * delta, 0.0, 1.0))


func face_point(p) -> void:
	if p == null:
		return
	var pt: Vector3 = p
	var d := Vector3(pt.x, 0, pt.z) - flat_pos()
	if d.length() > 0.01:
		rotation.y = atan2(-d.x, -d.z)


## Fast movement to a point (charge, leap). height > 0 makes it an arc.
func start_dash(to: Vector3, height: float, speed: float, on_land: Callable) -> void:
	var from := flat_pos()
	var dist := from.distance_to(to)
	dash = {"from": from, "to": to, "t": 0.0, "dur": maxf(0.15, dist / speed), "height": height, "on_land": on_land}
	casting = {}
	face_point(to)
	grounded = true
	vy = 0.0


func _tick_dash(delta: float) -> void:
	dash["t"] = float(dash["t"]) + delta
	var f := clampf(float(dash["t"]) / float(dash["dur"]), 0.0, 1.0)
	var p: Vector3 = (dash["from"] as Vector3).lerp(dash["to"], f)
	p.y = world.ground_y(p.x, p.z) + sin(f * PI) * float(dash["height"])
	position = p
	moved_this_tick = true
	if f >= 1.0:
		position.y = world.ground_y(p.x, p.z)
		var cb: Callable = dash["on_land"]
		dash = {}
		if cb.is_valid():
			cb.call()


func revive(pct: float, source: Unit) -> void:
	if alive:
		return
	alive = true
	auras.clear()
	_refresh_max_hp()
	hp = max_hp * pct
	resource = max_resource * 0.2 if resource_type == "mana" else 0.0
	combo = 0
	casting = {}
	if team == "enemy":
		return
	for e in world.units:
		if e.team != team and e.alive and e.in_combat:
			e.add_threat(self, 1.0)
	if nameplate:
		nameplate.modulate = color
	world.on_revived(self, source)


## Jump arc (also run on clients for the locally controlled character).
func tick_jump(delta: float) -> void:
	if grounded:
		return
	vy -= GRAVITY * delta
	position.y += vy * delta
	var g := _ground()
	if position.y <= g:
		position.y = g
		vy = 0.0
		grounded = true


func jump() -> void:
	if not alive or not grounded or team != "party":
		return
	grounded = false
	vy = JUMP_SPEED
	position.y = maxf(position.y, _ground() + 0.01)
	moved_this_tick = true


## The ground under this unit (0 in the flat raid arena).
func _ground() -> float:
	return world.ground_y(position.x, position.z) if world != null and world.terrain_ground else 0.0


## How high this unit is above the ground under it (jumping, leaping); 0 when standing, on hills too.
func air_height() -> float:
	return position.y - _ground()


## Moves toward a ground point. Returns true when arrived.
func move_toward_point(p: Vector3, delta: float, speed: float, turn := true) -> bool:
	var to := Vector3(p.x, 0.0, p.z) - flat_pos()
	var d := to.length()
	if d < 0.05:
		return true
	var step := minf(d, speed * get_mod("speed") * delta)
	var dir := to / d
	var y := position.y
	position = world.clamp_to_arena(position + dir * step)
	position.y = y
	moved_this_tick = true
	if turn:
		rotation.y = atan2(-dir.x, -dir.z)
	return step >= d
