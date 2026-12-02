class_name QuestLog
extends Node
## Quests (WorldData.QUESTS: chains of quests; the old WorldData.STORY is one legacy chain), one step at a time.
## A quest is {id, title, village, giver, steps: [...], reward: {xp, item}}; quests in a chain unlock in order.
## Step types (each has "type" and a "goal" line):
##   talk     - {npc, pages}: walk up to an NPC (a "!" floats over them) and press F
##   cutscene - {pages, speaker?}: dialog only, opens by itself, F advances
##   kill     - {targets: {name: count}}: report_kill(name) / PlaceRegion.beast_slain
##   collect  - {item, count, at?}: report_collect(item) per pickup
##   reach    - {place} or {at, radius}: walk there
##   escort   - {npc, to, radius}: bring the NPC there; report_escort_failed() restarts the step
##   sneak    - {to, radius, watchers: [{at, radius}]}: reach `to`, entering a watcher radius restarts the step
## Shows a tracker, a "[F] Talk" prompt and the dialog. Progress: save_data() / load_data() as
## {quest_id: step_index, "done": [ids]}; progress_changed carries it, progressed(step) the legacy step number.

signal progressed(step: int)
signal progress_changed(data: Dictionary)
signal quest_completed(quest: Dictionary)   # reward: quest["reward"] (Q1.3 pays it out)
signal item_rewarded(inst: String, in_bag: bool)   # C4.3: a rolled item instance "id@ilvl:rarity" was handed over

var hub: HubWorld
var step := -1              # legacy chain: index of its current quest (-1: not started, the farm's quest is running)
var chains: Array = []      # Array of chains; a chain is an Array of quests
var progress := {}          # quest id -> step index of the quest in progress
var done: Array = []        # ids of finished quests
var pending_items: Array = []   # C4.3: reward items that did not fit the full bag; retried on load / next reward (saved as "pending")
var _started := false
var _ui := false
var _killed := {}
var _collected := 0
var _in_game := false   # set up for a real game (not a headless test): start() runs WorldData.QUESTS
var _pages: Array = []
var _page := 0
var _dialog_open := false
var _dialog_cutscene := false
var _marker: Label3D
var _marker_on: Unit

# UI
var _tracker: PanelContainer
var _title: Label
var _goal: Label
var _prompt: Label
var _dialog: PanelContainer
var _dlg_name: Label
var _dlg_text: Label
var _dlg_btn: Button
var _banner: Label
var _banner_t := 0.0


## `headless` (or no world) skips all UI, for tests.
func setup(world: HubWorld, headless := false) -> QuestLog:
	hub = world
	_in_game = not headless and world != null
	chains = WorldData.QUESTS if _in_game else [legacy_chain()]   # (load_data keeps these)
	if not headless and world != null:
		_ui = true
		_build_ui()
	if hub != null:
		for r in hub.regions:   # (Thornwood's beasts; quest monsters and pickups on the island or in the places)
			(r as WorldRegion).beast_slain.connect(_on_beast_slain)
			(r as WorldRegion).item_picked.connect(report_collect)
	return self


## WorldData.STORY as one chain: every old step becomes a one-step quest.
static func legacy_chain() -> Array:
	var out: Array = []
	for s in WorldData.STORY:
		var st: Dictionary = (s as Dictionary).duplicate(true)
		if st.get("targets") is Array:
			var tg := {}
			for t in st["targets"]:
				tg[String(t)] = 1
			st["targets"] = tg
		out.append({"id": String(st["id"]), "title": String(st["title"]), "village": "", "giver": String(st.get("npc", "")),
			"steps": [st], "reward": {"xp": 0.0, "item": ""}})
	return out


## Replace the quest chains (the dev test chain, or WorldData.QUESTS) and start from scratch.
func use_chains(c: Array) -> void:
	chains = c
	progress.clear()
	done.clear()
	_reset_step()
	_started = true
	_refresh()


## Begin (or resume) the legacy story at a step (old saves: a single step number; -1 = not started).
func start(at_step: int) -> void:
	chains = WorldData.QUESTS if _in_game else [legacy_chain()]   # (in the game: the Millbrook chain; the step number counts its finished quests)
	progress.clear()
	done.clear()
	var lc: Array = chains[0]
	for i in mini(at_step, lc.size()):
		done.append(lc[i]["id"])
	_started = at_step >= 0
	_reset_step()
	_sync_step()
	_refresh()
	if current() != {}:
		_show_banner("New quest: " + String(current()["title"]))


## Restore saved progress: {quest_id: step_index, "done": [ids]}, or an old single step number.
func load_data(data: Variant) -> void:
	if data is int or data is float:
		start(int(data))
		return
	var d := data as Dictionary
	progress.clear()
	done = (d.get("done", []) as Array).duplicate()
	pending_items = (d.get("pending", []) as Array).duplicate()
	for k in d:
		if k != "done" and k != "pending" and k != SAVE_VER_KEY:
			progress[String(k)] = int(d[k])
	if int(d.get(SAVE_VER_KEY, 1)) < SAVE_VER:   # MB2: saves older than v2 predate the queen+rats merge in mb_rats
		_migrate_v1()
	_started = true
	_reset_step()
	_sync_step()
	_refresh()
	claim_pending()


## A dungeon's gate (WorldData.DUNGEONS "unlock": {quest, step}) is open for a saved quest state when that quest
## is finished or has reached the step.
static func gate_open(data: Dictionary, d: Dictionary) -> bool:
	data = upgraded(data)
	var u: Dictionary = d.get("unlock", {})
	if u.is_empty():
		return true
	var qid := String(u["quest"])
	return (data.get("done", []) as Array).has(qid) or int(data.get(qid, 0)) >= int(u["step"])


## This hero's dungeon gate: open unless a real game's hero has not been sent there yet (dev runs and heroes
## without a saved story are never locked).
func dungeon_open(d: Dictionary) -> bool:
	if not _in_game or not _started or not HeroProgress.active or d.get("unlock", {}).is_empty():
		return true
	return gate_open(save_data(), d)


## A kill that happens outside the hub (the dungeon boss) for the saved quest state: a kill step that wants just
## that one creature moves on. Returns true when the step advanced. Offline heroes only (HeroProgress.active).
static func record_saved_kill(kill_id: String) -> bool:
	if not HeroProgress.active:
		return false
	var cf := ConfigFile.new()
	cf.load(HeroProgress.path)
	var sec := "hero:" + HeroProgress.hero
	var data: Variant = cf.get_value(sec, "quests", null)
	if not data is Dictionary:
		return false
	var dd: Dictionary = upgraded(data as Dictionary).duplicate(true)
	var done_ids: Array = dd.get("done", [])
	for c in WorldData.QUESTS:
		for q in c:
			if done_ids.has(q["id"]):
				continue
			var steps: Array = q["steps"]
			var i := int(dd.get(q["id"], 0))
			if i >= steps.size():
				return false
			var j := i   # a boss killed ahead of the story (gate was open): skip to that kill step
			while j < steps.size() and not (String(steps[j].get("type", "")) == "kill" and (steps[j]["targets"] as Dictionary).has(kill_id)):
				j += 1
			if j < steps.size():
				i = j
			var st: Dictionary = steps[i]
			if String(st.get("type", "")) != "kill" or not (st["targets"] as Dictionary).has(kill_id) or (st["targets"] as Dictionary).size() != 1 or int(st["targets"][kill_id]) != 1:
				return false
			if i + 1 < steps.size():
				dd[q["id"]] = i + 1
			else:
				dd.erase(q["id"])
				done_ids.append(q["id"])
				dd["done"] = done_ids
			cf.set_value(sec, "quests", dd)
			cf.save(HeroProgress.path)
			print("[story] saved kill %s: %s -> step %d" % [kill_id, q["title"], i + 1])
			return true
	return false


const SAVE_VER_KEY := "_v"
const SAVE_VER := 2

## v1 mb_rats: 0 talk, 1 rats, 2 queen, 3 talk Hal, 4 king, 5 return. v2: 0 talk, 1 rats+queen, 2 talk Hal, 3 king, 4 return.
static func migrate_mb_rats_step(old: int) -> int:
	return old if old < 2 else (1 if old == 2 else old - 1)

## A raw saved quest dict brought to the current version (copy).
static func upgraded(data: Dictionary) -> Dictionary:
	if int(data.get(SAVE_VER_KEY, 1)) >= SAVE_VER:
		return data
	var d := data.duplicate()
	if d.has("mb_rats"):
		d["mb_rats"] = migrate_mb_rats_step(int(d["mb_rats"]))
	d[SAVE_VER_KEY] = SAVE_VER
	return d

func _migrate_v1() -> void:
	if progress.has("mb_rats"):
		progress["mb_rats"] = migrate_mb_rats_step(int(progress["mb_rats"]))


func save_data() -> Dictionary:
	var d := progress.duplicate()
	d[SAVE_VER_KEY] = SAVE_VER
	d["done"] = done.duplicate()
	if not pending_items.is_empty():
		d["pending"] = pending_items.duplicate()
	return d


## The quest in progress (first unfinished quest of the first chain that has one), or {}.
func active_quest() -> Dictionary:
	if not _started:
		return {}
	for c in chains:
		for q in c:
			if not done.has(q["id"]):
				return q
	return {}


## The current step, with its quest's "title" and "id" as "quest" merged in; {} when nothing is running.
func current() -> Dictionary:
	var q := active_quest()
	if q.is_empty():
		return {}
	var steps: Array = q["steps"]
	var i := clampi(int(progress.get(q["id"], 0)), 0, steps.size() - 1)
	var s: Dictionary = (steps[i] as Dictionary).duplicate()
	s["title"] = q["title"]
	s["quest"] = q["id"]
	s["village"] = String(q.get("village", ""))
	s["index"] = i
	s["of"] = steps.size()
	return s


func _sync_step() -> void:
	if not _started:
		step = -1
		return
	var n := 0
	for q in chains[0]:
		if done.has(q["id"]):
			n += 1
	step = n


func _reset_step() -> void:
	_killed.clear()
	_collected = 0


## Where the current step wants the hero (for the dev autopilot and a future map marker), or INF.
func target_position() -> Vector3:
	var q := current()
	match String(q.get("type", "")):
		"talk":
			var u := _npc(String(q["npc"]))
			return u.position if u != null else Vector3.INF
		"kill":
			var near := Vector3.INF   # (quest monsters: the nearest area to hunt in, not the monsters themselves)
			var from := hub.player.position if hub != null and hub.player != null else Vector3.ZERO
			for a in hunt_areas():
				var c: Vector2 = a["c"]
				if near == Vector3.INF or from.distance_to(Vector3(c.x, 0, c.y)) < from.distance_to(near):
					near = Vector3(c.x, 0, c.y)
			if near != Vector3.INF:
				return near
			for t in q["targets"]:   # (story beasts with no area: Thornwood's)
				if int(_killed.get(t, 0)) < int(q["targets"][t]):
					var b := _beast(String(t))
					if b != null and b.alive:
						return b.position
		"reach":
			if q.has("place"):
				var pl := WorldLayout.place(String(q["place"]))
				if not pl.is_empty():
					var c: Vector2 = pl.get("entry_n", pl["c"])
					return Vector3(c.x, 0, c.y)
			elif q.has("at"):
				return _at(q, q["at"])
		"collect":
			if q.has("at") and (q["at"] as Array).size() > 0:
				return _at(q, (q["at"] as Array)[0])
		"escort", "sneak":
			return _at(q, q["to"])
	return Vector3.INF


## The monster areas (WorldData.QUEST_SPAWNS) the current kill step still needs: [{c: hub-local Vector2 centre,
## r: radius, name, id}]. The minimap and the world map mark these for the hero to go and hunt in.
func hunt_areas() -> Array:
	var q := current()
	if String(q.get("type", "")) != "kill":
		return []
	var out: Array = []
	var seen := {}
	for t in q["targets"]:
		if int(_killed.get(t, 0)) >= int(q["targets"][t]):
			continue
		for va in WorldData.quest_areas(String(t)):
			var a: Dictionary = va[1]
			var key := String(va[0]) + "/" + String(a["id"])
			if seen.has(key):
				continue
			seen[key] = true
			out.append({"c": WorldLayout.quest_point(String(va[0]), a["at"]), "r": float(a["radius"]),
				"name": String(a["name"]), "id": String(a["id"])})
	return out


## A display name for a kill target: a story beast's, else the name its quest area gives it, else the id.
func _target_name(t: String) -> String:
	var b := _beast(t)
	if b != null:
		return b.unit_name
	for va in WorldData.quest_areas(t):
		for m in va[1]["monsters"]:
			if String(m[0]) == t:
				return String(m[1])
	return t.replace("_", " ").capitalize()


## A step's point ([x, z] from its village's centre: WorldLayout.quest_point) as a hub-local Vector3 (y 0).
func _at(st: Dictionary, p: Variant) -> Vector3:
	if p is Vector3:
		return p
	var v := WorldLayout.quest_point(String(st.get("village", "")), p)
	return Vector3(v.x, 0.0, v.y)


## Does the current step want this item picked up? (Quest pickups show only then.)
func wants_item(item: String) -> bool:
	var q := current()
	return String(q.get("type", "")) == "collect" and String(q["item"]) == item


func _npc(npc_id: String) -> Unit:
	if hub == null:
		return null
	for r in hub.regions:
		if r is PlaceRegion and (r as PlaceRegion).npcs.has(npc_id):
			return (r as PlaceRegion).npcs[npc_id]
		if r is PrologueWorld and (r as PrologueWorld).npcs.has(npc_id):
			return (r as PrologueWorld).npcs[npc_id]
	return null


func _beast(beast_id: String) -> Unit:
	if hub == null:
		return null
	for r in hub.regions:
		if r is PlaceRegion and (r as PlaceRegion).beasts.has(beast_id):
			return (r as PlaceRegion).beasts[beast_id]["unit"]
	var best: Unit = null   # (else the nearest living quest monster of that id: WorldData.QUEST_SPAWNS)
	for r in hub.regions:
		for m in (r as WorldRegion).mobs:
			if m.alive and String(m.get_meta("quest_id", "")) == beast_id and (best == null
					or m.position.distance_to(hub.player.position) < best.position.distance_to(hub.player.position)):
				best = m
	return best


## Levels come from quests, not XP (docs/NEW_HERO_START.md): reward.level = the hero level this quest brings them to.
func _grant_quest_xp(q: Dictionary) -> void:
	if hub == null:
		return
	var lvl := int((q.get("reward", {}) as Dictionary).get("level", 0))
	if lvl > 0:
		hub.grant_level(lvl, "quest " + String(q["id"]))


## C4.3 item reward: reward.loot = {zone?: "Millbrook", rank?: "elite", level?: int, armor?: "plate"} rolls a real
## instance "id@ilvl:rarity" via Loot.roll (guaranteed: re-rolled until the rank's drop chance hits). Zone defaults to
## the quest's village tier, level to the hero's. Goes to the bag; a full bag keeps it in pending_items (saved,
## retried by claim_pending() on load and on the next reward). The legacy reward.item string is untouched.
func _grant_quest_item(q: Dictionary) -> void:
	var r := q.get("reward", {}) as Dictionary
	if r.has("loot"):
		var spec := r["loot"] as Dictionary
		var zone := String(spec.get("zone", String(q.get("village", "")).capitalize()))
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var rank := String(spec.get("rank", "normal"))
		var level := int(spec.get("level", HeroProgress.level))
		var got: Array[String] = []
		for n in 50:
			got = Loot.roll(level, rank, String(spec.get("armor", "")), rng, zone)
			if not got.is_empty():
				break
		if not got.is_empty():
			pending_items.append(got[0])
	claim_pending()


## Move pending reward items into the bag; whatever does not fit stays pending.
func claim_pending() -> void:
	if pending_items.is_empty():
		return
	var left: Array[String] = []
	for inst in pending_items:
		var l := Wardrobe.take_into_bag([inst])
		if l.is_empty():
			_show_banner("Reward: " + String(inst).get_slice("@", 0).replace("_", " "))
			item_rewarded.emit(String(inst), true)
		else:
			left.append(String(inst))
			item_rewarded.emit(String(inst), false)
	pending_items = left
	if not left.is_empty():
		_show_banner("Bag full: reward item waiting")


## The current step is done: next step, or finish the quest (reward signal, chain unlocks the next one).
func _advance() -> void:
	var q := active_quest()
	if q.is_empty():
		return
	_reset_step()
	var i := int(progress.get(q["id"], 0)) + 1
	if i < (q["steps"] as Array).size():
		progress[q["id"]] = i
		progress_changed.emit(save_data())
		_refresh()
		return
	print("[story] completed: %s" % q["title"])
	_show_banner("Quest complete: " + String(q["title"]))
	progress.erase(q["id"])
	done.append(q["id"])
	_sync_step()
	quest_completed.emit(q)
	_grant_quest_xp(q)
	_grant_quest_item(q)
	progressed.emit(step)
	progress_changed.emit(save_data())
	_refresh()
	var nxt := active_quest()
	if not nxt.is_empty() and _ui and is_inside_tree():
		get_tree().create_timer(2.5).timeout.connect(func():
			if is_instance_valid(self) and not active_quest().is_empty():
				_show_banner("New quest: " + String(active_quest()["title"])))


## The step failed (spotted, escort died): start it over.
func _restart_step(msg: String) -> void:
	_reset_step()
	_show_banner(msg)
	_refresh()


func _on_beast_slain(bid: String) -> void:
	report_kill(bid)


## A creature (id or name) was defeated.
func report_kill(kill_name: String) -> void:
	var q := current()
	if String(q.get("type", "")) != "kill" or not (q["targets"] as Dictionary).has(kill_name):
		return
	_killed[kill_name] = mini(int(_killed.get(kill_name, 0)) + 1, int(q["targets"][kill_name]))
	_refresh()
	if (q["targets"] as Dictionary).keys().all(func(t): return int(_killed.get(t, 0)) >= int(q["targets"][t])):
		_advance()


## An item was picked up.
func report_collect(item: String) -> void:
	var q := current()
	if String(q.get("type", "")) != "collect" or String(q["item"]) != item:
		return
	_collected += 1
	_refresh()
	if _collected >= int(q["count"]):
		_advance()


func report_escort_failed() -> void:
	if String(current().get("type", "")) == "escort":
		_restart_step("The escort failed. Try again.")


## Check the hero's (and an escort's) position against the step: reach, escort arrival, sneak. Called every frame.
func update_positions(player_pos: Vector3, escort_pos := Vector3.INF) -> void:
	var q := current()
	match String(q.get("type", "")):
		"reach":
			if q.has("place"):
				if hub != null:
					for r in hub.regions:
						if r is PlaceRegion and (r as PlaceRegion).id == String(q["place"]) and (r as WorldRegion).in_area(player_pos):
							_advance()
							return
			elif _flat(player_pos, _at(q, q["at"])) <= float(q["radius"]):
				_advance()
		"escort":
			if escort_pos == Vector3.INF:
				var u := _npc(String(q["npc"]))
				if u != null:
					escort_pos = u.position
			if escort_pos != Vector3.INF and _flat(escort_pos, _at(q, q["to"])) <= float(q["radius"]):
				_advance()
		"sneak":
			for w in q.get("watchers", []):
				if _flat(player_pos, _at(q, w["at"])) <= float(w["radius"]):
					_restart_step("Spotted! Slip past unseen.")
					return
			if _flat(player_pos, _at(q, q["to"])) <= float(q["radius"]):
				_advance()


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _process(delta: float) -> void:
	if hub == null or hub.player == null or not _ui:
		return
	if _banner_t > 0.0:
		_banner_t -= delta
		_banner.modulate.a = clampf(_banner_t, 0.0, 1.0)
	hub.dialog_open = hub.dialog_open or _dialog_open
	var q := current()
	_prompt.visible = false
	var ty := String(q.get("type", ""))
	if ty == "talk":
		var u := _npc(String(q["npc"]))
		_place_marker(u)
		if u != null and not _dialog_open and hub.player.alive and hub.player.position.distance_to(u.position) < 5.0:
			_prompt.text = "[F]  Talk to %s" % u.unit_name
			_prompt.visible = true
	else:
		_place_marker(null)
		if ty == "cutscene" and not _dialog_open:
			talk()
		elif hub.player.alive:
			if ty == "escort":
				_follow(_npc(String(q["npc"])), delta)
			update_positions(hub.player.position)


## The escorted NPC keeps a couple of steps behind the hero. He walks straight at the hero (no pathfinding), so a fence
## or a wall pins him: after 1.5 s without progress, or when he falls far behind, he catches up (steps out beside the hero).
var _follow_still := 0.0


func _follow(u: Unit, delta: float) -> void:
	if u == null:
		return
	var to := hub.player.position - u.position
	to.y = 0.0
	if to.length() > 3.0:
		var before := u.position
		u.move_toward_point(hub.player.position - to.normalized() * 2.5, delta, 6.5)
		if u.position.distance_to(before) < 6.5 * delta * 0.3:
			_follow_still += delta
		else:
			_follow_still = 0.0
		if _follow_still > 1.5 or to.length() > 30.0:
			_follow_still = 0.0
			var back := hub.player.position - hub.player.forward() * 2.5
			u.position = Vector3(back.x, u.position.y, back.z)
	else:
		_follow_still = 0.0


## Press F next to the NPC (also used by the dev autopilot). Cutscene steps open anywhere.
func talk() -> bool:
	var q := current()
	var ty := String(q.get("type", ""))
	if (ty != "talk" and ty != "cutscene") or _dialog_open:
		return false
	var u: Unit = null
	var who := String(q.get("speaker", ""))
	if ty == "talk":
		u = _npc(String(q["npc"]))
		if hub != null:
			if u == null or hub.player.position.distance_to(u.position) > 5.5:
				return false
		if u != null:
			who = u.unit_name
	_pages = q["pages"]
	_page = 0
	_dialog_cutscene = ty == "cutscene"
	_dialog_open = true
	if _ui:
		_dlg_name.text = who
		_show_page()
		_dialog.visible = true
		if u != null:
			u.rotation.y = atan2(-(hub.player.position.x - u.position.x), -(hub.player.position.z - u.position.z))
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true


func _show_page() -> void:
	_dlg_text.text = String(_pages[_page])
	_dlg_btn.text = ("Next" if _page < _pages.size() - 1 else "Farewell") + "   [F]"


func next_page() -> void:
	if not _dialog_open:
		return
	_page += 1
	if _page < _pages.size():
		if _ui:
			_show_page()
		return
	_dialog_open = false
	if _ui:
		_dialog.visible = false
		hub.dialog_open = false
	_advance()


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo or k.keycode != KEY_F:
		return
	if _dialog_open:
		next_page()
		get_viewport().set_input_as_handled()
	elif talk():
		get_viewport().set_input_as_handled()


func _place_marker(u: Unit) -> void:
	if u == _marker_on:
		return
	if _marker != null:
		_marker.queue_free()
		_marker = null
	_marker_on = u
	if u == null:
		return
	_marker = Label3D.new()
	_marker.text = "!"
	_marker.font_size = 96
	_marker.outline_size = 14
	_marker.pixel_size = 0.004
	_marker.modulate = Color(1, 0.85, 0.2)
	_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.position = Vector3(0, 3.0, 0)
	u.add_child(_marker)



var _watchers: Node3D
var _watchers_key := ""

## Q2.2d: while a sneak step runs, its guards stand in the world with their vision rings.
func _sync_watchers() -> void:
	var q := current()
	var key := ""
	if hub != null and hub.prologue != null and String(q.get("type", "")) == "sneak":
		key = "%s/%d" % [q["quest"], int(progress.get(q["quest"], 0))]
	if key == _watchers_key:
		return
	_watchers_key = key
	if _watchers != null and is_instance_valid(_watchers):
		_watchers.queue_free()
	_watchers = null
	if key != "":
		var list: Array = []
		for w in q.get("watchers", []):
			list.append({"pos": _at(q, w["at"]), "radius": float(w["radius"])})
		_watchers = hub.prologue.make_watchers(list, _at(q, q["to"]))


func _refresh() -> void:
	_sync_watchers()
	if not _ui:
		return
	var q := current()
	_tracker.visible = q != {}
	if q == {}:
		return
	_title.text = String(q["title"])
	var line := "• " + String(q["goal"])
	match String(q["type"]):
		"kill":
			for t in q["targets"]:
				var need := int(q["targets"][t])
				var got := int(_killed.get(t, 0))
				line += "\n   %s %s%s" % ["✓" if got >= need else "–", _target_name(String(t)),
					"" if need <= 1 else " %d/%d" % [got, need]]
		"collect":
			line += "\n   – %s %d/%d" % [String(q["item"]), _collected, int(q["count"])]
	_goal.text = line


func _show_banner(text: String) -> void:
	if not _ui:
		return
	_banner.text = text
	_banner_t = 4.0
	_banner.modulate.a = 1.0


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.theme()
	layer.add_child(root)
	_tracker = PanelContainer.new()
	_tracker.add_theme_stylebox_override("panel", UITheme.iron_panel_hud())
	_tracker.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_tracker.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_tracker.offset_top = 16
	_tracker.offset_right = -16
	_tracker.custom_minimum_size = Vector2(340, 0)
	_tracker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tracker.visible = false
	root.add_child(_tracker)
	var tv := VBoxContainer.new()
	_tracker.add_child(tv)
	_title = UITheme.title("", 18)
	tv.add_child(_title)
	_goal = Label.new()
	_goal.add_theme_color_override("font_color", UITheme.TEXT)
	_goal.add_theme_font_size_override("font_size", 15)
	_goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_goal.custom_minimum_size = Vector2(320, 0)
	tv.add_child(_goal)
	_banner = UITheme.title("", 24, Color(1, 0.8, 0.45))
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.offset_top = 112
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.modulate.a = 0.0
	root.add_child(_banner)
	_prompt = UITheme.title("", 22, Color(1, 0.92, 0.6))
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.offset_top = -190
	_prompt.offset_bottom = -160
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.visible = false
	root.add_child(_prompt)
	_dialog = PanelContainer.new()
	_dialog.add_theme_stylebox_override("panel", UITheme.parchment())
	_dialog.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_dialog.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dialog.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dialog.offset_bottom = -130
	_dialog.custom_minimum_size = Vector2(660, 0)
	_dialog.visible = false
	root.add_child(_dialog)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 10)
	_dialog.add_child(dv)
	_dlg_name = UITheme.title("", 22, UITheme.INK)
	dv.add_child(_dlg_name)
	_dlg_text = Label.new()
	_dlg_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dlg_text.custom_minimum_size = Vector2(620, 0)
	_dlg_text.add_theme_color_override("font_color", UITheme.INK)
	_dlg_text.add_theme_font_size_override("font_size", 17)
	dv.add_child(_dlg_text)
	_dlg_btn = Button.new()
	_dlg_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_dlg_btn.custom_minimum_size = Vector2(220, 40)
	_dlg_btn.pressed.connect(next_page)
	dv.add_child(_dlg_btn)
