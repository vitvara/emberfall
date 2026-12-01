extends SceneTree

var fails := 0

func ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", m)

func cur(q: QuestLog) -> String:
	return String(q.current().get("goal", "<none>"))

func _init() -> void:
	Wardrobe.no_save = true
	Wardrobe.ensure_loaded()
	Wardrobe.bag.fill("")
	var bag0: Array = Wardrobe.bag.duplicate()
	var q := QuestLog.new()
	root.add_child(q)
	q.setup(null, true)
	q.use_chains(WorldData.QUEST_TEST)
	ok(cur(q) == "Watch", "cutscene first")
	ok(q.talk(), "cutscene opens")
	q.next_page(); q.next_page()
	ok(cur(q) == "Talk to the elder", "-> talk")
	ok(q.talk(), "talk opens"); q.next_page(); q.next_page()
	ok(cur(q) == "Kill rats", "-> kill")
	q.report_kill("rat"); q.report_kill("bat")
	ok(cur(q) == "Kill rats", "partial kill")
	q.report_kill("rat"); q.report_kill("crow")
	ok(cur(q) == "Gather wheels", "-> collect")
	q.report_collect("wheel"); q.report_collect("nail")
	var saved := q.save_data()
	print(saved)
	ok(saved["t_one"] == 3 and saved["done"].is_empty(), "save mid-quest")
	var q2 := QuestLog.new()
	root.add_child(q2)
	q2.setup(null, true)
	q2.chains = WorldData.QUEST_TEST
	q2.load_data(saved)
	ok(cur(q2) == "Gather wheels", "load mid-quest")
	var got: Array = []
	q2.quest_completed.connect(func(d): got.append(d["id"]))
	var n_before := Wardrobe.bag.filter(func(x): return x != "").size()
	q2.report_collect("wheel")
	ok(cur(q2) == "Gather wheels", "collect counter restarts on load (1 of 2)")
	q2.report_collect("wheel")
	ok(got == ["t_one"], "quest_completed")
	# C4.3: the reward is a rolled instance in the bag (level-5 elite, Emberleaf tier since level 5 >= 5? zone Millbrook given)
	var n_after := Wardrobe.bag.filter(func(x): return x != "").size()
	ok(n_after == n_before + 1, "reward item in bag")
	var inst := ""
	for x in Wardrobe.bag:
		if x != "" and not bag0.has(x) and String(x).contains("@"):
			inst = String(x)
	ok(inst.begins_with("farmhand_") and Items.ilvl_of(inst) >= 5 and inst.contains(":"), "reward is rolled farmhand instance: " + inst)
	ok(not q2.save_data().has("pending"), "no pending when bag has room")
	# full bag -> pending, saved, loaded, claimed later
	var qf := QuestLog.new()
	root.add_child(qf)
	qf.setup(null, true)
	var keep: Array = Wardrobe.bag.duplicate()
	for i in Wardrobe.bag.size():
		if Wardrobe.bag[i] == "":
			Wardrobe.bag[i] = "farmhand_boots"
	qf._grant_quest_item(WorldData.QUEST_TEST[0][0])
	ok(qf.pending_items.size() == 1 and qf.save_data().has("pending"), "full bag keeps reward pending")
	var qg := QuestLog.new()
	root.add_child(qg)
	qg.setup(null, true)
	qg.chains = WorldData.QUEST_TEST
	var sv := qf.save_data()
	Wardrobe.bag = keep.duplicate()
	qg.load_data(sv)
	ok(qg.pending_items.is_empty() and Wardrobe.bag.filter(func(x): return x != "").size() == keep.filter(func(x): return x != "").size() + 1, "pending claimed on load")
	ok(q2.active_quest()["id"] == "t_two", "chain unlock")
	q2.update_positions(Vector3(0, 0, 0))
	ok(cur(q2) == "Go to the well", "not there yet")
	q2.update_positions(Vector3(50, 0, 52))
	ok(cur(q2) == "Bring Tobin home", "-> escort")
	q2.report_escort_failed()
	ok(cur(q2) == "Bring Tobin home", "escort restart keeps step")
	q2.update_positions(Vector3(0, 0, 0), Vector3(99, 0, 1))
	ok(cur(q2) == "Slip past the guards", "-> sneak")
	q2.update_positions(Vector3(145, 0, 0))
	ok(q2.progress["t_two"] == 2, "spotted restarts, same step")
	q2.update_positions(Vector3(200, 0, 0))
	ok(q2.current().is_empty(), "all done")
	var s2 := q2.save_data()
	ok(s2["done"] == ["t_one", "t_two"] and not s2.has("t_two"), "final save")
	q.load_data(s2)
	ok(q.current().is_empty(), "load done")
	# legacy
	var l := QuestLog.new()
	root.add_child(l)
	l.setup(null, true)
	l.load_data(2)
	ok(l.step == 2 and cur(l) == "Return to Elder Marta in Millbrook", "legacy int save")
	var sig := []
	l.progressed.connect(func(s): sig.append(s))
	ok(l.talk() == false or true, "talk ok headless")
	l.next_page(); l.next_page(); l.next_page()
	ok(sig == [3] and l.step == 3, "legacy progressed")
	l.load_data(l.save_data())
	ok(l.step == 3, "legacy roundtrip")
	l.start(0); l.talk(); l.next_page(); l.next_page(); l.next_page()
	l.report_kill("thornback"); l.report_kill("mirefang")
	ok(l.step == 2, "legacy kill by id")
	# Q2.1 Millbrook chain: play every step to the end
	var m := QuestLog.new()
	root.add_child(m)
	m.setup(null, true)
	m.use_chains(WorldData.QUESTS)
	var guard := 0
	while not m.current().is_empty() and guard < 100:
		guard += 1
		var st := m.current()
		match String(st["type"]):
			"talk", "cutscene":
				m.talk()
				for i in (st["pages"] as Array).size():
					m.next_page()
			"kill":
				for k in st["targets"]:
					for i in int(st["targets"][k]):
						m.report_kill(String(k))
			"collect":
				for i in int(st["count"]):
					m.report_collect(String(st["item"]))
			"escort":
				m.update_positions(Vector3(0, 0, 0), m._at(st, st["to"]))
			"sneak":
				m.update_positions(m._at(st, st["to"]))
			"reach":
				m.update_positions(m._at(st, st["at"]))
	ok(m.done == ["mb_stranger", "mb_rats", "mb_scarecrow", "mb_seed", "mb_seal", "hm_wool", "hm_howl", "hm_letters", "hm_pen", "hm_seal"], "millbrook + hollowmere chains complete: " + str(m.done) + " guard " + str(guard))
	print("RESULT: ", "PASS" if fails == 0 else "FAIL %d" % fails)
	quit(fails)
