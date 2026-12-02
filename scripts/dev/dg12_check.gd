extends SceneTree
## DG12: the Rat Warrens gate lock and the Rat King quest step. godot --headless --script scripts/dev/dg12_check.gd

var fails := 0

func ok(c: bool, m: String) -> void:
	print(("ok   " if c else "FAIL ") + m)
	if not c:
		fails += 1

func _init() -> void:
	HeroProgress.path = "user://dg12_check.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(HeroProgress.path))
	HeroProgress.select("Dg12")
	var dg: Dictionary = WorldData.DUNGEONS["millbrook"]
	var qs: Array = WorldData.QUESTS[0]
	var rats: Dictionary = {}
	for q in qs:
		if q["id"] == "mb_rats":
			rats = q
	var st: Array = rats["steps"]
	ok(String(st[3]["type"]) == "kill" and st[3]["targets"].has("rat_king"), "step 3 is the rat_king kill")
	var save_q := func(d: Dictionary):
		var cf := ConfigFile.new()
		cf.load(HeroProgress.path)
		cf.set_value("hero:Dg12", "quests", d)
		cf.save(HeroProgress.path)
	var load_q := func() -> Dictionary:
		var cf := ConfigFile.new()
		cf.load(HeroProgress.path)
		return cf.get_value("hero:Dg12", "quests", {})
	var d0 := {"done": ["mb_stranger"], "mb_rats": 0}
	ok(not QuestLog.gate_open(d0, dg), "locked at step 0")
	ok(not QuestLog.gate_open({"done": ["mb_stranger"], "mb_rats": 1, "_v": 2}, dg), "locked while clearing the mill")
	ok(not QuestLog.gate_open({"done": ["mb_stranger"], "mb_rats": 2, "_v": 2}, dg), "locked before Hal's permission is talked through")
	ok(QuestLog.gate_open({"done": ["mb_stranger"], "mb_rats": 3, "_v": 2}, dg), "open after Hal talk (step 3)")
	ok(QuestLog.gate_open({"done": ["mb_stranger", "mb_rats"]}, dg), "open when quest done")
	# a King kill with the quest at an earlier step skips ahead (no loop back to the giant rats)
	save_q.call({"done": ["mb_stranger"], "mb_rats": 1, "_v": 2})
	ok(QuestLog.record_saved_kill("rat_king"), "King kill skips ahead from step 1")
	ok(int(load_q.call()["mb_rats"]) == 4, "now at the Hal reward step")
	save_q.call({"done": ["mb_stranger"], "mb_rats": 3, "_v": 2})
	ok(QuestLog.record_saved_kill("rat_king"), "King kill advances step 3")
	ok(int(load_q.call()["mb_rats"]) == 4, "now at the Hal reward step")
	ok(not QuestLog.record_saved_kill("rat_king"), "no double count")
	# the live QuestLog accepts the saved state and the next step is Hal's reward
	var q := QuestLog.new()
	root.add_child(q)
	q.setup(null, true)
	q.chains = WorldData.QUESTS
	q.load_data(load_q.call())
	ok(String(q.current().get("goal", "")) == "Return to Hal", "tracker: Return to Hal")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(HeroProgress.path))
	print("DG12 check: %d fail" % fails)
	quit(fails)
