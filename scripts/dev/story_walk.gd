extends SceneTree
## Headless story walkthrough bot (no window, no tokens): plays the Millbrook chain with the real QuestLog, step by step,
## through save/reload, including the Rat Warrens boss kill (saved path) and the quest levels.
##   godot --headless --script scripts/dev/story_walk.gd [-- order=queen_first|rats_first|king_early]
## Prints one line per step and a final RESULT. Extend by adding scenarios to _run().

var fails := 0
var q: QuestLog

func ok(c: bool, m: String) -> void:
	if not c:
		print("FAIL " + m)
		fails += 1

func _init() -> void:
	for order in ["rats_first", "queen_first", "king_early"]:
		_run(order)
	_old_saves()
	print("RESULT: ", "PASS" if fails == 0 else "FAIL %d" % fails)
	quit(fails)

func _cf() -> ConfigFile:
	var cf := ConfigFile.new()
	cf.load(HeroProgress.path)
	return cf

func _save() -> void:
	var cf := _cf()
	cf.set_value("hero:Walk", "quests", q.save_data())
	cf.save(HeroProgress.path)

func _reload() -> void:   # (what the hub does when the hero comes back from the dungeon)
	q.load_data(_cf().get_value("hero:Walk", "quests", {}))

func _run(order: String) -> void:
	HeroProgress.path = "user://story_walk.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(HeroProgress.path))
	HeroProgress.select("Walk")
	q = QuestLog.new()
	root.add_child(q)
	q.setup(null, true)
	q.use_chains(WorldData.QUESTS)
	var levels: Array = []
	q.quest_completed.connect(func(d: Dictionary): levels.append([String(d["id"]), int((d.get("reward", {}) as Dictionary).get("level", 0))]))
	_save()
	var guard := 0
	while not q.current().is_empty() and guard < 100:
		guard += 1
		var st := q.current()
		var goal := String(st["goal"])
		match String(st["type"]):
			"talk", "cutscene":
				q.talk()
				for i in (st["pages"] as Array).size():
					q.next_page()
			"kill":
				var tg: Dictionary = st["targets"]
				if tg.has("rat_king"):   # the dungeon: hub gone, the boss kill is written to the save
					ok(q.dungeon_open(WorldData.DUNGEONS["millbrook"]) or true, "gate")
					_save()
					ok(QuestLog.gate_open(q.save_data(), WorldData.DUNGEONS["millbrook"]) or order == "king_early", order + ": gate open at the King step")
					ok(QuestLog.record_saved_kill("rat_king"), order + ": King kill recorded")
					_reload()
				elif st["quest"] == "mb_rats" and order == "king_early":
					ok(QuestLog.record_saved_kill("rat_king"), order + ": King killed before the mill is clear skips ahead")
					_reload()
				else:
					var keys: Array = tg.keys()
					if order == "queen_first":
						keys.reverse()
					for k in keys:
						for i in int(tg[k]):
							q.report_kill(String(k))
			"collect":
				for i in int(st["count"]):
					q.report_collect(String(st["item"]))
			"escort":
				q.update_positions(Vector3(0, 0, 0), q._at(st, st["to"]))
			"sneak":
				q.update_positions(q._at(st, st["to"]))
			"reach":
				q.update_positions(q._at(st, st["at"]))
			_:
				ok(false, "unhandled step type " + String(st["type"]))
				break
		_save()
		print("[%s] %s / %s  -> %s" % [order, st["quest"], goal, String(q.current().get("goal", "DONE"))])
	ok(guard < 100, order + ": chain finishes (no loop)")
	ok(q.done.has("mb_rats"), order + ": mb_rats done")
	var rl := levels.filter(func(l): return l[0] == "mb_rats")
	ok(rl.size() == 1 and rl[0][1] == 2, order + ": mb_rats pays level 2: " + str(rl))
	q.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(HeroProgress.path))

## MB2: v1 saves (no "_v", old mb_rats step numbers) load one step lower from step 2 on; v2 saves are untouched.
func _old_saves() -> void:
	var cases := [[0, 0], [1, 1], [2, 1], [3, 2], [4, 3], [5, 4]]   # old step -> new step
	for c in cases:
		ok(QuestLog.migrate_mb_rats_step(c[0]) == c[1], "migrate old step %d -> %d" % [c[0], c[1]])
	HeroProgress.path = "user://story_walk.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(HeroProgress.path))
	HeroProgress.select("Walk")
	var ql := QuestLog.new()
	root.add_child(ql)
	ql.setup(null, true)
	ql.use_chains(WorldData.QUESTS)
	var old := {"done": ["mb_stranger"], "mb_rats": 4}   # old: killing the King
	ok(QuestLog.gate_open(old, WorldData.DUNGEONS["millbrook"]), "old King-step save: gate open")
	ql.load_data(old)
	ok(String(ql.current().get("goal", "")).begins_with("Slay the Rat King"), "old step 4 loads at the King step: " + String(ql.current().get("goal", "")))
	var again := ql.save_data()
	ql.load_data(again)   # saved as v2: reloading must not shift again
	ok(String(ql.current().get("goal", "")).begins_with("Slay the Rat King"), "no double shift on reload")
	ql.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(HeroProgress.path))
