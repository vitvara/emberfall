class_name DungeonWorld
extends RaidWorld
## An instanced dungeon (docs/DUNGEONS.md §1–2): a party of 5 walks a chain of rooms and tunnels built from
## WorldData.DUNGEONS[<village>]["layout"], fights its monster packs and, at the bottom, the boss.
##   Packs pull together when a hero comes within their aggro range (or one of them is hit).
##   Wipe: after a few seconds everyone stands at the entrance again; packs already killed stay dead, the rest
##   reset (the boss goes back to sleep on his throne).
##   Win (the boss falls): boss loot (Loot.roll, dungeon-boss rank) and kill XP (HeroProgress), then a way out
##   opens behind the throne; walking into it (or back out through the entrance) emits exit_requested and main
##   puts the hero back at the cave mouth on the island.
## Same net_role idea as RaidWorld ("offline" now; "server"/"client" for the online finder, DG10).
## DG1 stand-ins: plain rock rooms and tunnels (cave kit art: DG3, layout: DG7), rats as packs and a scaled
## Rat Queen as the boss (DG8/DG9), the follow-the-leader bots below (real tunnel AI: DG2).

signal exit_requested(won: bool)

const TUNNEL_HW := 2.6        # half-width of a tunnel's walkable floor
const UNIT_M := 0.5           # units keep this far inside the walls
const FOLLOW_GAP := 2.2       # followers walk this far apart along the leader's trail
const REGROUP_T := 8.0        # out of combat this long: fallen heroes get back up (stand-in until rests, DG2)
const WIPE_T := 4.0           # seconds between the last hero falling and the party standing at the entrance
const DOOR_R := 1.8           # walk this close to a door's curtain to go through
const ROCK := "Rock_Medium_%d"

var vid := ""
var d: Dictionary = {}
var dlevel := 1
var rooms: Array = []         # Rect2 on x/z
var tunnels: Array = []       # [Vector2 a, Vector2 b] room centre to room centre
var props: Array = []         # [Vector2 centre, radius]: solid things standing on the floor
var packs: Array = []         # {"mobs": Array, "aggro", "pulled", "dead", "boss"}
var route: Array = []         # Vector3: the entrance, each room's centre in order, the exit
var entrance := Vector3.ZERO  # where the party stands at the start and after a wipe
var door := Vector3.ZERO      # the entrance curtain (walking back into it leaves)
var exit_pos := Vector3.ZERO  # the way out behind the boss (open once he falls)
var exit_open := false
var cleared := false
var wipes := 0
var trail: Array = []         # the leader's footsteps (Vector3), newest last: followers walk them
var log_every := 0.0          # dev (--dgauto): print a status line this often (game seconds), 0 = off
var _log_t := 0.0
var _wipe_t := -1.0
var _calm_t := 0.0
var _door_armed := false
var _left := false
var _loot_rng := RandomNumberGenerator.new()
var _env_node: WorldEnvironment
var _base_env: Environment
var _hidden_lights: Array = []
var _rock_m: Material
var _floor_m: Material
var map: DungeonMap           # the round map in the corner (M: the whole warren)


## roster: [{"class", "peer" (0 = bot), "name"}] as RaidWorld.setup_roster; local_peer controls `player`.
func setup_dungeon(village: String, roster: Array, local_peer: int, autoplay: bool) -> void:
	vid = village
	d = WorldData.DUNGEONS.get(vid, {})
	if not d.has("layout"):
		push_error("dungeon: no layout for '%s'" % vid)
		return
	dlevel = int(d.get("level", 1))
	started = true
	countdown = 0.0
	_loot_rng.randomize()
	_read_layout()
	if visuals:
		_build_cave()
		_setup_env()
	_spawn_party(roster, local_peer, autoplay)
	_spawn_packs()
	if visuals and player != null:
		_hero_glow()
		map = DungeonMap.new()
		add_child(map)
		map.setup_dungeon(self)
	print("[dungeon] %s (%s): %d rooms, %d packs + %s, party %s" % [d["name"], vid, rooms.size(), packs.size() - 1,
		boss.unit_name, ", ".join(party_all().map(func(u): return "%s/%s L%d" % [u.unit_name, u.class_id, u.level]))])


static func _v2(a: Array) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))


static func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), 0.0, float(a[1]))


func _read_layout() -> void:
	var L: Dictionary = d["layout"]
	for r in L["rooms"]:
		var s := _v2(r["size"])
		rooms.append(Rect2(_v2(r["at"]) - s * 0.5, s))
	for t in L["tunnels"]:
		tunnels.append([(rooms[int(t[0])] as Rect2).get_center(), (rooms[int(t[1])] as Rect2).get_center()])
	entrance = _v3(L["entrance"])
	exit_pos = _v3(L["exit"])
	door = Vector3(entrance.x, 0.0, (rooms[0] as Rect2).end.y - 0.7)   # (the entrance room's +z wall)
	route = [entrance]
	for r in rooms:
		var c := (r as Rect2).get_center()
		route.append(Vector3(c.x, 0.0, c.y))
	route.append(exit_pos)


# ------------------------------------------------------------------ walkable floor (solid walls)

func _inside(q: Vector2, m: float) -> bool:
	for r in rooms:
		if (r as Rect2).grow(-m).has_point(q):
			return true
	for t in tunnels:
		if q.distance_to(_seg_closest(q, t[0], t[1])) <= TUNNEL_HW - m:
			return true
	return false


static func _seg_closest(q: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	return a + ab * clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)


## The nearest floor point at least m inside the walls (the union of rooms and tunnels).
func _nearest_inside(q: Vector2, m: float) -> Vector2:
	var best := q
	var bd := INF
	for r in rooms:
		var g := (r as Rect2).grow(-m)
		var p := Vector2(clampf(q.x, g.position.x, g.end.x), clampf(q.y, g.position.y, g.end.y))
		if p.distance_squared_to(q) < bd:
			bd = p.distance_squared_to(q)
			best = p
	for t in tunnels:
		var c := _seg_closest(q, t[0], t[1])
		var off := q - c
		var hw := TUNNEL_HW - m
		var p := q if off.length() <= hw else c + off.normalized() * hw
		if p.distance_squared_to(q) < bd:
			bd = p.distance_squared_to(q)
			best = p
	return best


func clamp_to_arena(p: Vector3) -> Vector3:
	var q := Vector2(p.x, p.z)
	for pr in props:
		var c: Vector2 = pr[0]
		var r: float = float(pr[1]) + 0.45
		if q.distance_to(c) < r:
			q = c + ((q - c).normalized() if q.distance_to(c) > 0.001 else Vector2.RIGHT) * r
	if not _inside(q, UNIT_M):
		q = _nearest_inside(q, UNIT_M)
	return Vector3(q.x, p.y, q.y)


## PlayerController: the camera stays on this side of the cave walls (fraction of the way a→b that is clear).
func camera_clip(a: Vector3, b: Vector3) -> float:
	var n := maxi(1, ceili(a.distance_to(b) / 0.25))
	for i in range(1, n + 1):
		var p := a.lerp(b, float(i) / n)
		if not _inside(Vector2(p.x, p.z), 0.9):
			return float(i - 1) / n
	return 1.0


# ------------------------------------------------------------------ the party and the monsters

## Everyone fights at the hero's level (a saved hero's, --level, else the dungeon's own).
func _party_level() -> int:
	if HeroProgress.active:
		return HeroProgress.level
	if HeroProgress.dev_level > 0:
		return clampi(HeroProgress.dev_level, 1, Progression.LEVEL_CAP)
	return dlevel


func _spawn_party(roster: Array, local_peer: int, autoplay: bool) -> void:
	var lvl := _party_level()
	for i in roster.size():
		var r: Dictionary = roster[i]
		var u := Unit.new()
		u.world = self
		var is_local: bool = int(r["peer"]) != 0 and int(r["peer"]) == local_peer
		u.is_player = is_local    # (before setup_class: the hero wears their own look and gear)
		u.setup_class(String(r["class"]), String(r["name"]))
		u.net_id = i
		u.owner_peer = int(r["peer"])
		u.level = lvl
		u._compute_stats()
		u.max_hp = u.max_hp_base
		u.hp = u.max_hp
		if u.resource_type == "mana":
			u.resource = u.max_resource
		u.position = _entrance_spot(i, roster.size())
		u.net_pos = u.position
		var side := -1.0 if i % 2 == 0 else 1.0
		u.set_meta("side", side)
		if is_local:
			player = u
		if net_role != "client" and (u.owner_peer == 0 or (is_local and autoplay)):
			var b := DungeonBot.new(u, self, side)
			b.lead = is_local
			u.brain = b
		_register(u)


## Two loose rows just inside the entrance, facing in.
func _entrance_spot(i: int, n: int) -> Vector3:
	var row := i % 2
	var col := float(i / 2) - float((n - 1) / 2) * 0.5
	return clamp_to_arena(entrance + Vector3(col * 2.2 + row * 1.1, 0.0, -row * 1.6))


func _spawn_packs() -> void:
	var L: Dictionary = d["layout"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(d["id"]))
	for pi in (L["packs"] as Array).size():
		var pk: Dictionary = L["packs"][pi]
		var c := _v2(pk["at"])
		var list: Array = []
		for e in pk["mobs"]:
			for k in int(e[1]):
				list.append(e)
		var mobs: Array = []
		for k in list.size():
			var e: Array = list[k]
			var a := TAU * k / list.size() + rng.randf_range(-0.3, 0.3)
			var p := c if list.size() == 1 else c + Vector2.from_angle(a) * rng.randf_range(1.6, 2.8)
			mobs.append(_spawn_mob(String(e[0]), String(e[2]) if e.size() > 2 else "", p, rng.randf() * TAU, pi, false))
		packs.append({"mobs": mobs, "aggro": float(pk.get("aggro", 8.0)), "pulled": false, "dead": false, "boss": false})
	var bd: Dictionary = L["boss"]
	boss = _spawn_mob(String(bd["mob"]), String(d.get("boss", "")), _v2(bd["at"]), PI, packs.size(), true)
	boss.is_boss = true
	boss.untargetable = true   # asleep on his throne until the party comes close
	packs.append({"mobs": [boss], "aggro": float(bd.get("aggro", 12.0)), "pulled": false, "dead": false, "boss": true})


## A monster from WorldData.MONSTERS at the dungeon's level (or its own, if higher); elites x2, the boss x3.
func _spawn_mob(id: String, nm: String, p: Vector2, yaw: float, group: int, is_boss: bool) -> Unit:
	var ros := WorldData.monster(id)
	var rank := String(ros.get("rank", "normal"))
	var lvl := maxi(int(ros.get("level_min", 1)), dlevel)
	var k := 3.0 if is_boss else (2.0 if rank != "normal" else 1.0)
	var u := Unit.new()
	u.world = self
	u.setup_mob(nm if nm != "" else String(ros.get("name", id)), 1000.0, 100.0, 2.0 if is_boss else (1.2 if k > 1.0 else 0.9),
		Models.make_monster(String(ros.get("model", "M1")), k, rank != "normal"), 2.6 * k, 1.7 * k,
		lvl, rank, String(ros.get("archetype", "balanced")))
	u.net_id = _next_id
	_next_id += 1
	u.position = clamp_to_arena(Vector3(p.x, 0.0, p.y))
	u.rotation.y = yaw
	u.net_pos = u.position
	_register(u)
	var br := MobBrain.new(u, self)   # (home = where it stands now)
	br.group = group
	br.aggro_radius = 0.0              # (the pack's aggro is the dungeon's: any hero, not just the player)
	br.leash = 80.0
	br.speed = 4.8 if is_boss else 5.6
	u.brain = br
	return u


# ------------------------------------------------------------------ queries (bots fight only what is pulled)

func whelps_alive() -> Array:
	return units.filter(func(u): return u.team == "enemy" and u.alive and not u.is_boss and u.in_combat and not u.untargetable)


func boss_phase() -> int:
	return 1   # (no dragon flying in: the camera never leans toward the boss)


func boss_air_time() -> float:
	return 0.0


## The party walks behind this hero: the player while standing, else the tank.
func leader() -> Unit:
	if player != null and player.alive:
		return player
	return tank()


## A follower's place on the leader's trail: a few metres back per place in the line, a little to its side.
func follow_spot(u: Unit):
	var lead := leader()
	if lead == null or lead == u:
		return null
	var line := party_all().filter(func(p): return p != lead)
	var want := FOLLOW_GAP * (line.find(u) + 1)
	var acc := 0.0
	var prev := lead.flat_pos()
	var at := prev
	for i in range(trail.size() - 1, -1, -1):
		var p: Vector3 = trail[i]
		var seg := prev.distance_to(p)
		if acc + seg >= want:
			at = prev.lerp(p, (want - acc) / maxf(seg, 0.001))
			break
		acc += seg
		prev = p
		at = p
	var dir := lead.flat_pos() - at
	var side: float = u.get_meta("side", 1.0)
	if dir.length() > 0.1:
		at += Vector3(-dir.z, 0.0, dir.x).normalized() * side * 0.8
	return clamp_to_arena(at)


## Where a bot leading the party walks (dev --dgauto): toward the next living pack (then the way out once the
## boss is dead). Short of that pack's room it follows the centre line of the tunnel out of the room it is in
## (a carrot a few metres ahead), so it never walks into a wall corner.
func lead_goal(b) -> Variant:
	var u: Unit = b.unit
	var target := rooms.size() - 1
	var goal := exit_pos
	if not cleared:
		for pk in packs:
			if pk["dead"]:
				continue
			var m: Unit = (pk["mobs"] as Array).filter(func(x): return x.alive)[0]
			target = _room_of(m.flat_pos())
			goal = m.flat_pos()
			break
	var q := Vector2(u.position.x, u.position.z)
	var r := -1
	for i in rooms.size():
		if (rooms[i] as Rect2).has_point(q):
			r = i
			break
	if r < 0:   # in a tunnel: tunnel t joins rooms t and t + 1 (the layout is a chain)
		var best := INF
		for t in tunnels.size():
			var dd := q.distance_to(_seg_closest(q, tunnels[t][0], tunnels[t][1]))
			if dd < best:
				best = dd
				r = t
	if r >= target or r >= tunnels.size():
		return goal
	var a: Vector2 = tunnels[r][0]
	var e: Vector2 = tunnels[r][1]
	var c := _seg_closest(q, a, e)
	var carrot := c + (e - a).normalized() * (4.0 if q.distance_to(c) < 1.5 else 0.5)
	return Vector3(carrot.x, 0.0, carrot.y)


func _room_of(p: Vector3) -> int:
	for i in rooms.size():
		if (rooms[i] as Rect2).has_point(Vector2(p.x, p.z)):
			return i
	return rooms.size() - 1


# ------------------------------------------------------------------ loop

func tick(delta: float) -> void:
	if net_role == "client":
		client_tick(delta)
		return
	_tick_packs()
	super.tick(delta)
	_tick_state(delta)


func start_combat() -> void:
	pass   # (combat follows the packs: _tick_state)


## A pack pulls together: a hero inside its aggro range, or one of it already fighting (hit by a stray spell).
func _tick_packs() -> void:
	for i in packs.size():
		var pk: Dictionary = packs[i]
		if pk["dead"]:
			continue
		var live: Array = (pk["mobs"] as Array).filter(func(m): return m.alive)
		if live.is_empty():
			pk["dead"] = true
			pk["pulled"] = false
			print("[dungeon] pack %d down (t=%.1f)" % [i, fight_time])
			continue
		if pk["pulled"]:
			if not live.any(func(m): return m.in_combat):   # (reset: home and whole again)
				pk["pulled"] = false
				if pk["boss"]:
					boss.untargetable = true
			continue
		for m in live:
			if m.in_combat or not (m as Unit).damage_by.is_empty():
				var t: Unit = (m as Unit).get_threat_target()
				_pull(i, t if t != null else leader())
				break
		if pk["pulled"]:
			continue
		for u in party_alive():
			if live.any(func(m): return (m as Unit).flat_pos().distance_to(u.flat_pos()) < float(pk["aggro"])):
				_pull(i, u)
				break


## MobBrain asks its world to pull its group.
func pull_group(group: int, target: Unit) -> void:
	if group >= 0 and group < packs.size():
		_pull(group, target)


func _pull(i: int, who: Unit) -> void:
	var pk: Dictionary = packs[i]
	if pk["pulled"] or who == null:
		return
	pk["pulled"] = true
	if pk["boss"]:
		boss.untargetable = false
		boss_emote("%s rises from his throne of bones!" % boss.unit_name)
	for m in pk["mobs"]:
		if m.alive:
			(m as Unit).add_threat(who, 1.0)
			m.in_combat = true
	print("[dungeon] pull pack %d (%d mobs) by %s" % [i, (pk["mobs"] as Array).filter(func(m): return m.alive).size(), who.unit_name])


func _tick_state(delta: float) -> void:
	if log_every > 0.0:
		_log_t += delta
		if _log_t >= log_every:
			_log_t = 0.0
			var lead := leader()
			print("[dungeon] status: leader %s at %s, combat %s, alive %d/5, packs left %d" % [lead.unit_name if lead else "-",
				lead.flat_pos().snapped(Vector3.ONE * 0.1) if lead else Vector3.ZERO, combat_active, party_alive().size(),
				packs.filter(func(p): return not p["dead"]).size()])
	var fighting := units.any(func(u): return u.team == "enemy" and u.alive and u.in_combat)
	if fighting and not combat_active:
		combat_active = true
		fight_time = 0.0
		_calm_t = 0.0
	elif not fighting and combat_active:
		combat_active = false
	# The wipe: everyone back at the entrance
	if _wipe_t >= 0.0:
		_wipe_t -= delta
		if _wipe_t < 0.0:
			_reset_after_wipe()
		return
	if not combat_active:
		_calm_t += delta
		if _calm_t > REGROUP_T:
			_calm_t = 0.0
			_regroup()
	# The leader's footsteps
	var lead := leader()
	if lead != null:
		if trail.is_empty() or (trail[-1] as Vector3).distance_to(lead.flat_pos()) > 1.0:
			trail.append(lead.flat_pos())
			if trail.size() > 120:
				trail.pop_front()
	# Doors: back out through the entrance (once the hero has stepped away from it), or out behind the throne
	if player != null and player.alive and not _left:
		var dd := player.flat_pos().distance_to(door)
		if dd > 4.5:
			_door_armed = true
		elif _door_armed and dd < DOOR_R:
			_leave(false)
		if exit_open and player.flat_pos().distance_to(exit_pos) < DOOR_R + 0.6:
			_leave(true)


func _check_end() -> void:
	if _wipe_t < 0.0 and not party_all().is_empty() and party_alive().is_empty():
		_wipe_t = WIPE_T
		wipes += 1
		_say("Your party has fallen… the warren drags you back to its mouth.", Color(1, 0.35, 0.3))
		print("[dungeon] wipe %d (t=%.1f)" % [wipes, fight_time])


func _reset_after_wipe() -> void:
	var party := party_all()
	for i in party.size():
		var u: Unit = party[i]
		_stand_up(u, 1.0)
		u.position = _entrance_spot(i, party.size())
		u.rotation.y = 0.0
		force_position(u)
	for pk in packs:
		if pk["dead"]:
			continue
		for m in pk["mobs"]:
			if m.alive:
				_reset_mob(m)
		pk["pulled"] = false
	boss.untargetable = true
	for h in hazards:
		h.queue_free()
	hazards.clear()
	for z in zones:
		z.queue_free()
	zones.clear()
	trail.clear()
	combat_active = false
	_door_armed = false
	_say("Back at the drain mouth. The packs you killed stay dead.", Color(1, 0.85, 0.5))
	print("[dungeon] reset after wipe %d: %d packs left" % [wipes, packs.filter(func(p): return not p["dead"]).size()])


## A hero back on their feet (after a wipe, or the regroup after a fight), healed to pct.
func _stand_up(u: Unit, pct: float) -> void:
	var was_dead := not u.alive
	u.alive = true
	u.auras.clear()
	u.casting = {}
	u.dash = {}
	u.target = null
	u.hp = u.max_hp * pct
	u.grounded = true
	u.vy = 0.0
	if u.resource_type == "mana":
		u.resource = maxf(u.resource, u.max_resource * pct)
	if was_dead:
		if u.nameplate:
			u.nameplate.modulate = u.color
		if u.model != null and u.model.has_method("play"):
			u.model.play("wake")


func _reset_mob(m: Unit) -> void:
	var br := m.brain as MobBrain
	m.threat.clear()
	m.damage_by.clear()
	m.target = null
	m.in_combat = false
	m.forced_target = null
	m.forced_target_time = 0.0
	m.auras.clear()
	m.casting = {}
	m.hp = m.max_hp
	if br != null:
		m.position = br.home
		m.rotation.y = br.home_yaw
		br._returning = false


## Quiet for a while after a fight: whoever fell gets back up beside the leader (stand-in for rests and the
## healer's resurrection, DG2).
func _regroup() -> void:
	var lead := leader()
	if lead == null:
		return
	for u in party_all():
		if not u.alive:
			_stand_up(u, 0.5)
			u.position = clamp_to_arena(lead.position + Vector3(randf_range(-2, 2), 0, randf_range(1, 3)))
			force_position(u)
			_say("%s gets back up." % u.unit_name, Color(1, 0.95, 0.6))


func _leave(won: bool) -> void:
	_left = true
	print("[dungeon] leaving %s (%s)" % [d.get("name", vid), "cleared" if won else "through the entrance"])
	exit_requested.emit(won)


# ------------------------------------------------------------------ kills, XP, loot

func on_unit_died(u: Unit) -> void:
	super.on_unit_died(u)
	if u.team != "enemy" or net_role == "client":
		return
	print("[dungeon] killed %s (level %d %s, t=%.1f)" % [u.unit_name, u.level, u.rank, fight_time])
	_grant_kill_xp(u)
	if u == boss:
		_victory()


## Offline: every kill of the party gives the hero XP by the monster's level and rank (as in the open world).
func _grant_kill_xp(u: Unit) -> void:
	if net_role != "offline" or not HeroProgress.active or player == null:
		return
	var rank := u.rank if Progression.RANK_XP.has(u.rank) else "normal"
	grant_xp(Progression.mob_xp(u.level, rank), "dungeon kill")


func grant_xp(n: float, source := "") -> void:
	if not HeroProgress.active or player == null:
		return
	print("[xp] %s +%.1f" % [source, n])
	var gained := HeroProgress.add_xp(n)
	float_text(player, "+%d XP" % maxi(1, roundi(n)), Color(0.75, 0.55, 1.0), false)
	if gained <= 0:
		return
	player.level = HeroProgress.level
	player._compute_stats()
	player.max_hp = player.max_hp_base
	player.hp = player.max_hp
	if player.resource_type == "mana":
		player.resource = player.max_resource
	emote.emit("Level %d!" % player.level)
	_say("You reached level %d." % player.level, Color(1, 0.85, 0.3))
	print("[xp] LEVEL UP -> %d" % HeroProgress.level)
	Sfx.play("level_up")


## The boss is dead: his loot (dungeon-boss drop: 2 items of the village's gear tier) goes into the hero's bag,
## and the way out opens behind the throne.
func _victory() -> void:
	cleared = true
	boss_emote("%s is dead!" % boss.unit_name)
	var at: String = Wardrobe.WEARS.get(player.class_id, [""])[0] if player != null else ""
	var items := Loot.roll(boss.level, "dungeon_boss", at, _loot_rng, vid.capitalize())
	var names: Array = []
	for it in items:
		names.append(String(Items.get_item(it).get("name", Items.base_of(it))))
	if net_role == "offline" and HeroProgress.active and not items.is_empty():
		var left := Wardrobe.take_into_bag(items)
		if not left.is_empty():
			_say("Bag full: %d item%s left behind." % [left.size(), "" if left.size() == 1 else "s"], Color(1, 0.5, 0.4))
	if not names.is_empty():
		_say("%s dropped: %s" % [boss.unit_name, ", ".join(names)], Color(0.95, 0.8, 0.45))
	print("[dungeon] loot: %s" % [items])
	exit_open = true
	if visuals:
		_door_arch(exit_pos + Vector3(0, 0, -0.5), 0.0, true)
	_say("A way out opens behind the throne.", Color(0.6, 1.0, 0.45))
	print("[dungeon] %s cleared (wipes %d), exit open at %s" % [d.get("name", vid), wipes, exit_pos])


# ------------------------------------------------------------------ the cave (stand-in rooms, DG3 replaces)

func _build_cave() -> void:
	var cave := Node3D.new()
	cave.name = "Cave"
	add_child(cave)
	_rock_m = AreaDress._rp("rock", 0.75, 0.3, 0.5, Color(0.08, 0.13, 0.06), 0.42)
	# H10: worn fieldstone flags, light enough to read (the old near-black mould floor showed nothing)
	_floor_m = AreaDress._rp("fieldstone", 0.88, 0.4, 0.3, Color(0.16, 0.2, 0.11), 0.28)
	# Floor: ONE slab under every room and tunnel (reaching under the walls). Per-room and per-tunnel slabs
	# overlapped with coplanar tops (tunnels run centre to centre) and z-fought: the floor flickered.
	var fb := rooms[0] as Rect2
	for r in rooms:
		fb = fb.merge(r)
	for t in tunnels:
		fb = fb.expand(t[0]).expand(t[1])
	fb = fb.grow(TUNNEL_HW + 4.0)
	var fc := fb.get_center()
	Models.part(cave, Models.box(fb.size.x, 0.6, fb.size.y), _floor_m, Vector3(fc.x, -0.3, fc.y))
	# The cistern's standing water (shallow: feet stay in it)
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.05, 0.08, 0.04, 0.72)
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water.roughness = 0.08
	water.metallic = 0.3
	for i in rooms.size():
		if String(d["layout"]["rooms"][i].get("id", "")) == "cistern":
			var c := (rooms[i] as Rect2).get_center()
			Models.part(cave, Models.box(rooms[i].size.x, 0.02, rooms[i].size.y), water, Vector3(c.x, 0.14, c.y)) \
				.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_build_walls(cave)
	_door_arch(door, PI, false)


## Rough rock walls round the floor: rocks along every room edge and tunnel side, left out where a tunnel
## opens into a room. Two courses (a low wide one, a taller narrower one set back) so no gap shows.
func _build_walls(cave: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(d["id"]) + "walls")
	var spots: Array = []   # [Vector2 point on the wall line, Vector2 outward normal]
	for r in rooms:
		var g := r as Rect2
		var edges := [[g.position, Vector2(g.end.x, g.position.y), Vector2(0, -1)],
			[Vector2(g.end.x, g.position.y), g.end, Vector2(1, 0)],
			[g.end, Vector2(g.position.x, g.end.y), Vector2(0, 1)],
			[Vector2(g.position.x, g.end.y), g.position, Vector2(-1, 0)]]
		for e in edges:
			var a: Vector2 = e[0]
			var b: Vector2 = e[1]
			var n := ceili(a.distance_to(b) / 2.4)
			for k in n + 1:
				var p := a.lerp(b, float(k) / n)
				if not _in_tunnel(p + (e[2] as Vector2) * 0.3, -1):
					spots.append([p, e[2]])
	for ti in tunnels.size():
		var a: Vector2 = tunnels[ti][0]
		var b: Vector2 = tunnels[ti][1]
		var dir := (b - a).normalized()
		var nrm := Vector2(-dir.y, dir.x)
		var n := ceili(a.distance_to(b) / 2.4)
		for k in n + 1:
			for s in [-1.0, 1.0]:
				var p: Vector2 = a.lerp(b, float(k) / n) + nrm * s * TUNNEL_HW
				if not _in_room(p, 0.4) and not _in_tunnel(p + nrm * s * 0.3, ti):
					spots.append([p, nrm * s])
	var meshes: Array = []
	if ResourceLoader.exists(WorldRegion.NAT + (ROCK % 1) + ".gltf"):
		for i in 3:
			meshes.append(WorldRegion._nat_mesh(ROCK % (i + 1))[0])
	else:
		meshes.append(Models.box(1, 1, 1))
	var xfs: Array = []
	for i in meshes.size():
		xfs.append([])
	for sp in spots:
		var p: Vector2 = sp[0]
		var nrm: Vector2 = sp[1]
		var yaw := atan2(nrm.x, nrm.y)
		for course in 2:
			var mi := rng.randi() % meshes.size()
			var aabb: AABB = (meshes[mi] as Mesh).get_aabb()
			var want := Vector3(rng.randf_range(2.8, 3.6), rng.randf_range(3.2, 4.2), rng.randf_range(1.8, 2.4))
			if course == 1:
				want = Vector3(rng.randf_range(2.6, 3.3), rng.randf_range(3.0, 4.0), rng.randf_range(1.6, 2.2))
			var s := Vector3(want.x / maxf(aabb.size.x, 0.1), want.y / maxf(aabb.size.y, 0.1), want.z / maxf(aabb.size.z, 0.1))
			var basis := Basis.from_euler(Vector3(rng.randf_range(-0.12, 0.12), yaw + rng.randf_range(-0.35, 0.35), rng.randf_range(-0.1, 0.1))).scaled(s)
			var out := 0.7 + want.z * 0.5 + (0.6 if course == 1 else 0.0)   # (the inner face on the wall line, rough)
			var base_y := -0.35 if course == 0 else want.y * 0.55
			var c := Vector3(p.x + nrm.x * out, base_y, p.y + nrm.y * out)
			var centre := aabb.get_center()
			var origin := c - basis * Vector3(centre.x, aabb.position.y, centre.z)
			(xfs[mi] as Array).append(Transform3D(basis, origin))
	for i in meshes.size():
		AreaDress._multi(cave, meshes[i], _rock_m, xfs[i])
	print("[dungeon] cave: %d wall rocks" % [spots.size() * 2])
	# Torches on the walls every so often (a post and iron cup, a flame, warm light)
	var timber := AreaDress._rp("timber", 0.7, 0.3, 0.45)
	var iron := Models.mat(Color(0.09, 0.08, 0.075), 0.0, 0.6)
	var step := 0
	for sp in spots:
		step += 1
		if step % 5 != 2:
			continue
		var p: Vector2 = sp[0]
		var nrm: Vector2 = sp[1]
		if door.distance_to(Vector3(p.x, 0, p.y)) < 5.0 or exit_pos.distance_to(Vector3(p.x, 0, p.y)) < 5.0:
			continue
		var at := Vector3(p.x - nrm.x * 0.25, 0.0, p.y - nrm.y * 0.25)
		Models.part(cave, Models.box(0.22, 2.6, 0.22), timber, at + Vector3(0, 1.3, 0), Vector3(-nrm.y * 0.06, 0, nrm.x * 0.06))
		Models.part(cave, Models.cyl(0.2, 0.12, 0.34), iron, at + Vector3(0, 2.68, 0))
		var fire := Vfx.emitter({"amount": 12, "lifetime": 0.6, "one_shot": false, "vmin": 0.6, "vmax": 1.2,
			"direction": Vector3.UP, "spread": 10.0, "box": Vector3(0.08, 0.05, 0.08), "size": 0.45,
			"shader": "flame_solid", "tall": 1.5, "colors": [Color(1, 0.85, 0.5, 1), Color(1, 0.45, 0.1, 0.9),
			Color(0.6, 0.12, 0.03, 0.5), Color(0.2, 0.05, 0.05, 0)]})
		fire.position = at + Vector3(0, 2.86, 0)
		cave.add_child(fire)
		var l := OmniLight3D.new()
		l.position = at + Vector3(-nrm.x * 0.6, 3.0, -nrm.y * 0.6)
		l.light_color = Color(1.0, 0.55, 0.22)
		l.omni_range = 14.0
		l.light_energy = 2.8
		cave.add_child(l)
		DungeonGate._flicker(l, 2.8, 0.35, 0.12 + 0.02 * (step % 5))
		props.append([Vector2(at.x, at.z), 0.25])


## Wall building: is q inside a room (grown by g) / a tunnel's floor (not counting tunnel `skip`)?
func _in_room(q: Vector2, g: float) -> bool:
	for r in rooms:
		if (r as Rect2).grow(g).has_point(q):
			return true
	return false


func _in_tunnel(q: Vector2, skip: int) -> bool:
	for i in tunnels.size():
		if i != skip and q.distance_to(_seg_closest(q, tunnels[i][0], tunnels[i][1])) < TUNNEL_HW:
			return true
	return false


## A stone door frame with the dungeon's green energy curtain (DungeonGate._vortex): the entrance (closed=false
## for the look only) and, once the boss falls, the way out. yaw: local +z points into the room.
func _door_arch(at: Vector3, yaw: float, _exit: bool) -> void:
	var root := Node3D.new()
	root.name = "DoorArch"
	root.position = at + Basis(Vector3.UP, yaw) * Vector3(0, 0, 0.9)   # (the curtain where `at` is)
	root.rotation.y = yaw
	add_child(root)
	var stone := AreaDress._rp("rock", 0.78, 0.25, 0.42, Color(0.1, 0.16, 0.08), 0.42)
	var dark := Models.mat(Color(0.03, 0.028, 0.025), 0.0, 1.0)
	var hw := DungeonGate.MOUTH_W * 0.5
	var h := DungeonGate.MOUTH_H
	for sx in [-1.0, 1.0]:
		Models.part(root, Models.box(1.3, h + 0.6, 1.6), stone, Vector3(sx * (hw + 0.6), (h + 0.6) * 0.5 - 0.3, DungeonGate.PORTAL_Z))
		Models.part(root, Models.box(1.7, 0.5, 2.0), stone, Vector3(sx * (hw + 0.6), 0.1, DungeonGate.PORTAL_Z + 0.1))
		var pc: Vector3 = root.transform * Vector3(sx * (hw + 0.6), 0, DungeonGate.PORTAL_Z)
		props.append([Vector2(pc.x, pc.z), 0.95])
	Models.part(root, Models.box(DungeonGate.MOUTH_W + 3.2, 1.0, 1.9), stone, Vector3(0, h + 0.5, DungeonGate.PORTAL_Z))
	Models.part(root, Models.box(DungeonGate.MOUTH_W + 0.4, h + 0.4, 0.3), dark, Vector3(0, h * 0.5, DungeonGate.PORTAL_Z - 0.7))
	DungeonGate._vortex(root)


## Gloom: the arena's sky and sun go dark, a black cave with green-grey fog; torches give the light.
func _setup_env() -> void:
	for n in get_tree().root.find_children("*", "WorldEnvironment", true, false):
		_env_node = n
	if _env_node != null and _env_node.environment != null:
		_base_env = _env_node.environment
		var e: Environment = _base_env.duplicate()
		e.background_mode = Environment.BG_COLOR
		e.background_color = Color(0.008, 0.01, 0.008)
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color(0.46, 0.52, 0.44)   # (H10: gloomy but readable: rats show on the flags)
		e.ambient_light_energy = 1.45
		e.fog_enabled = true
		e.fog_light_color = Color(0.04, 0.055, 0.04)
		e.fog_density = 0.011
		e.fog_sky_affect = 0.0
		e.fog_height_density = 0.0
		e.volumetric_fog_albedo = Color(0.3, 0.36, 0.26)
		_env_node.environment = e
	for l in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		if not is_ancestor_of(l) and (l as DirectionalLight3D).visible:
			(l as DirectionalLight3D).visible = false
			_hidden_lights.append(l)


## A faint warm glow round the hero (a carried lamp's spill): the floor and the rats right round the party
## read between the torches.
func _hero_glow() -> void:
	var l := OmniLight3D.new()
	l.name = "HeroGlow"
	l.position = Vector3(0, 2.6, 0)
	l.light_color = Color(1.0, 0.78, 0.5)
	l.omni_range = 9.0
	l.omni_attenuation = 1.4
	l.light_energy = 1.1
	player.add_child(l)


func _exit_tree() -> void:
	if _env_node != null and is_instance_valid(_env_node) and _base_env != null:
		_env_node.environment = _base_env
	for l in _hidden_lights:
		if is_instance_valid(l):
			(l as DirectionalLight3D).visible = true


# ------------------------------------------------------------------ party bots (stand-in; DG2 replaces)

## A party bot in the dungeon: out of a fight it walks the leader's trail (the leading bot, --dgauto, walks room
## to room toward the next pack); in a fight it is BotBrain, fighting only what is pulled (whelps_alive) and
## standing round its target instead of round the raid's dragon.
class DungeonBot extends BotBrain:
	var lead := false
	var _walking := false

	func tick(delta: float) -> void:
		_delta = delta
		if not unit.alive or unit.is_dashing():
			return
		if not world.combat_active:
			if unit.target != null and (not unit.target.alive or unit.target.untargetable or not unit.target.in_combat):
				unit.target = null
			var moving := _travel(delta)
			if unit.role == GameData.ROLE_HEALER and not unit.is_casting():
				_act_healer(moving)
			return
		# Others give the tank a moment to grab the pack
		if unit.role != GameData.ROLE_TANK and world.tank() != null and world.fight_time < 1.0:
			return
		_choose_target()
		if _avoid(delta):
			_act(true)
			return
		_act(_position(delta))

	func _travel(delta: float) -> bool:
		var goal = world.lead_goal(self) if lead else world.follow_spot(unit)
		if goal == null:
			return false
		var dist := unit.flat_pos().distance_to(goal)
		if dist > (0.8 if lead else 1.8):
			_walking = true
		if _walking and dist < 0.6:
			_walking = false
		if not _walking:
			return false
		unit.move_toward_point(goal, delta, GameData.MOVE_SPEED)
		return true

	func _desired_slot():
		var t: Unit = unit.target
		match unit.role:
			GameData.ROLE_TANK:
				return null if t == null else _melee_spot_on(t)
			GameData.ROLE_MELEE:
				if t == null:
					return null
				if t.is_boss:
					return world.clamp_to_arena(t.flat_pos() + t.right() * side * (t.radius + 1.6))
				return _melee_spot_on(t)
			_:
				var anchor: Unit = t
				var tk: Unit = world.tank()
				if unit.role == GameData.ROLE_HEALER:
					anchor = tk
				elif anchor == null and tk != null:
					anchor = tk.target if tk.target != null else tk
				if anchor == null or anchor == unit:
					return null
				var far := 11.0 if unit.role == GameData.ROLE_RANGED else 8.0
				var away := unit.flat_pos() - anchor.flat_pos()
				if away.length() <= far + 4.0:
					return null
				return world.clamp_to_arena(anchor.flat_pos() + away.normalized() * far)
