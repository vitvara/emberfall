extends Node3D
## Entry point: menus, the Outpost, solo raids, online raids and the dedicated server.
##
## Dedicated server (no window):  godot --headless --path . -- --server [--port=24565]
## Headless balance test:         godot --headless --path . -- --sim --class=arcanist --runs=5

var world: RaidWorld  # the raid this client plays (or offline practice)
var raids: Array = []  # dedicated server: one RaidWorld per war party in battle
var hub: HubWorld  # the Outpost: walked before a raid (online: shared with everyone on the realm)
var controller: PlayerController
var hud: RaidHUD
var menu: MenuUI
var menu_camera: Camera3D
var preview: Node3D
var last_class := "warden"
var last_auto := false
var dedicated := false
var _args := {}


## Quitting: the scripts' static caches let go while the renderer is still up (no leaks printed at exit).
func _exit_tree() -> void:
	Shutdown.clear_caches()


func _ready() -> void:
	_args = _parse_args()
	if _args.has("sim"):
		_run_sim(_args)
		return
	Net.main = self
	Cursors.setup()
	if not _args.has("server") and CharModel.available():
		CharModel.request(CharModel.all_models())   # (every hero model loads on worker threads from the start)
	Net.raid_started.connect(_client_raid_started)
	Net.back_in_lobby.connect(return_to_lobby)
	Net.disconnected.connect(_on_disconnected)
	if _args.has("server"):
		_start_dedicated()
		return
	_build_arena()
	hud = RaidHUD.new()
	add_child(hud)
	hud.retry_requested.connect(_on_retry)
	hud.menu_requested.connect(_back_to_menu)
	hud.lobby_requested.connect(func(): Net.request("to_lobby"))
	hud.leave_requested.connect(func(): Net.request("leave_party"))
	hud.surrender_requested.connect(_on_surrender)
	hud.quit_requested.connect(_quit_game)
	menu = MenuUI.new()
	add_child(menu)
	menu.play_requested.connect(_play_hero)
	menu.char_select_requested.connect(_to_char_select)
	menu.solo_raid_requested.connect(func(): _start_solo(last_class, last_auto))
	menu.preview_changed.connect(_set_preview_hero)
	menu.preview_weight.connect(_preview_weight)
	menu.view_changed.connect(_menu_view)
	menu.connect_requested.connect(_connect_realm)
	menu.login_requested.connect(func(u: String, p: String): Net.login(u, p))
	menu.register_requested.connect(func(u: String, p: String): Net.register_account(u, p))
	menu.logout_requested.connect(_logout)
	menu.quit_requested.connect(_quit_game)
	menu.rejoin_requested.connect(func(): Net.request("rejoin"))
	menu.hub_requested.connect(_close_overlay)
	Net.connected.connect(func(): menu.on_connected())
	Net.auth_result.connect(_on_auth)
	Net.rejoin_offered.connect(func(info: Dictionary):
		if world == null:
			menu.show_rejoin(info))
	Net.lobby_changed.connect(_on_lobby_changed)
	_dev_flags()


# ------------------------------------------------------------------ modes

## The open world (Outpost, Ashen Causeway, Brannoc's farm) is one map. A new hero starts on the farm
## road and walks north to the Outpost; once the farm is saved, heroes start in the Outpost.
func _start_offline(class_id: String, autoplay: bool, hero_name := "You", pos: Array = []) -> void:
	await _enter_hub(class_id, autoplay, not _farm_done(), hero_name, pos)


## Enter World from character select: offline into the local open world, online into the realm's.
var _playing := ""   # the hero being played (back from a raid the realm puts it where it joined)


func _play_hero(hero: Dictionary, autoplay: bool) -> void:
	var cid := String(hero["class"])
	_playing = String(hero["name"])
	Races.player = Races.of(hero)                           # (how this hero looks: race and body)
	Wardrobe.select(_playing, cid, Races.player)           # (their own bag and what they wear)
	HeroProgress.select(_playing)                          # (their level and XP)
	menu.remember("hero", cid)
	var pos: Array = hero.get("pos", [])
	if menu.offline:
		await _start_offline(cid, autoplay, String(hero["name"]), pos)
		return
	Net.request("play_char", [String(hero["name"])])
	await _enter_online_hub(not _farm_done() and not _args.has("skipfarm"), cid, String(hero["name"]), pos)
	if _args.has("farmbot"):
		_farm_dev()


## Game menu > Character Select: leave the world (online, still logged in to the realm).
func _to_char_select() -> void:
	if Net.logged_in:
		Net.request("leave_world")   # (the realm keeps where the hero stands and sends the roster back)
	_clear_fight()
	_show_menu_scene()
	if Net.logged_in:
		menu.show_online_chars()
	else:
		menu.show_screen("chars")


func _farm_done() -> bool:
	return bool(menu.cfg_value("farm_done", false))


## Hook the farm's quest and the story after it to the player's saved progress (dev runs never save).
func _watch_farm() -> void:
	if hub.farm == null:
		_watch_island()
		return
	var dev := _args.has("farm") or _args.has("farmbot") or _args.has("story")
	hub.farm.completed.connect(func():
		if not dev:
			menu.remember("farm_done", true)
		hub.quests.start(0))
	hub.quests.progressed.connect(func(st: int):
		if not dev:
			menu.remember("story_step", st))
	if _args.has("story"):
		hub.quests.start(int(_args["story"]))
	elif hub.farm.stage == FarmRegion.Stage.DONE:
		hub.quests.start(int(menu.cfg_value("story_step", 0)))
		if hub.quests.current() != {} and not hub.online:
			hub.player.position = hub.farm.position + FarmRegion.FARM_SPAWN   # the journey goes on from the farm


## The island (the baked prologue), offline: the quest chains (WorldData.QUESTS) from Millbrook on, progress
## kept per hero in client.cfg ([hero:<name>] quests). Dev: --quest=<quest id> starts at that quest (no saving).
func _watch_island() -> void:
	if hub.prologue == null or hub.online:
		return
	var q := hub.quests
	print("[xp] hero %s level %d xp %d/%d" % [HeroProgress.hero, HeroProgress.level, HeroProgress.xp, Progression.xp_to_next(HeroProgress.level)])
	if _args.has("quest"):   # (--quest=<id>[:<step>])
		var before: Array = []
		var qparts := String(_args["quest"]).split(":")
		for c in WorldData.QUESTS:
			for qq in c:
				if String(qq["id"]) == qparts[0]:
					var qd := {"done": before}
					if qparts.size() > 1:
						qd[qparts[0]] = int(qparts[1])
					q.load_data(qd)
					q._show_banner("New quest: " + String(qq["title"]))
					return
				before.append(String(qq["id"]))
		push_warning("--quest: no quest " + String(_args["quest"]))
	var saved: Variant = null
	if HeroProgress.active:
		var cf := ConfigFile.new()
		cf.load(HeroProgress.path)
		saved = cf.get_value("hero:" + HeroProgress.hero, "quests", null)
	if saved is Dictionary:
		q.load_data(saved)
	else:
		q.start(0)
	if HeroProgress.active:
		q.progress_changed.connect(func(d: Dictionary):
			var cf := ConfigFile.new()
			cf.load(HeroProgress.path)   # (keep the file's other keys and sections)
			cf.set_value("hero:" + HeroProgress.hero, "quests", d)
			cf.save(HeroProgress.path))


## Offline: the open world; walking through the Outpost's portal starts the raid.
func _enter_hub(class_id: String, autoplay: bool, start_farm := false, hero_name := "You", pos: Array = []) -> void:
	if Net.is_net():
		Net.leave()
	last_class = class_id
	last_auto = autoplay
	_clear_fight()
	if preview:
		preview.visible = false
	hub = HubWorld.new()
	add_child(hub)
	hub.loading = _loading_screen()
	await hub.setup(class_id, false, hero_name, start_farm, (_farm_done() or _args.has("story")) and not start_farm)
	_place_saved(pos)
	_watch_farm()
	hub.portal_entered.connect(func(): _start_solo(last_class, last_auto))
	hub.dungeon_requested.connect(func(v: String, roster: Array): _enter_dungeon(v, roster))
	hub.leave_requested.connect(func(): menu.show_screen("game_menu"))
	hub.player_changed.connect(func(): hud.bind_training(hub, hub.controller))
	hud.bind_training(hub, hub.controller)
	menu.hide_all()


## The loading screen over the world while HubWorld.setup builds it (it frees itself when done).
func _loading_screen() -> LoadingScreen:
	var ls := LoadingScreen.new()
	add_child(ls)
	menu.hide_all()
	return ls


## Online: logged-in players (and parties back from a raid) walk the realm's shared world. A new hero
## starts on the farm (its quest runs locally).
func _enter_online_hub(start_farm := false, cid := "", hero_name := "", pos: Array = []) -> void:
	_clear_fight()
	if preview:
		preview.visible = false
	_set_preview_hero("")
	if cid == "":
		cid = Net.avatar_class(Net.my_id())
	if cid == "":
		cid = String(menu.cfg_value("hero", "warden"))
	if hero_name == "":
		hero_name = _playing if _playing != "" else String(menu.cfg_value("last_hero", Net.my_name))
	if pos.is_empty():   # (back from a raid: where the realm kept this hero, i.e. where it joined the raid)
		for h in Net.my_chars:
			if String(h["name"]) == hero_name:
				pos = h.get("pos", [])
	hub = HubWorld.new()
	add_child(hub)
	hub.loading = _loading_screen()
	await hub.setup(cid, true, hero_name, start_farm, _farm_done() and not start_farm)
	_place_saved(pos)
	_watch_farm()
	hub.portal_entered.connect(func(): menu.show_screen("party"))
	hub.party_requested.connect(func(): menu.show_screen("party"))   # (the dungeon panel's "Create party")
	hub.leave_requested.connect(func(): menu.show_screen("game_menu"))
	hub.player_changed.connect(func(): hud.bind_training(hub, hub.controller))
	hud.bind_training(hub, hub.controller)
	menu.hide_all()
	_hub_dev()


## Closing the game menu, the War Party window or the rejoin screen: back to the open world (or, not in
## it, to character select).
func _close_overlay() -> void:
	if hub != null:
		menu.hide_all()
	elif Net.logged_in:
		menu.show_online_chars()


func _on_lobby_changed() -> void:
	if hub == null or not hub.online:
		return
	var cid := Net.avatar_class(Net.my_id())
	if cid != "" and cid != String(menu.cfg_value("hero", "")):
		menu.remember("hero", cid)


func _start_solo(class_id: String, autoplay: bool) -> void:
	if Net.is_net():
		Net.leave()
	last_class = class_id
	last_auto = autoplay
	_make_world("offline", RaidWorld.solo_roster(class_id), 1, autoplay)


## Offline (DG1): into a village's dungeon (DungeonWorld) with this roster (DungeonPanel.roster_of); its exit (or
## Esc > Leave) brings the hero back to the cave mouth on the island.
func _enter_dungeon(v: String, roster: Array, autoplay := false) -> void:
	_clear_fight()
	await get_tree().process_frame   # (the open world hands its sky and sun back before the cave takes them)
	if preview:
		preview.visible = false
	var dw := DungeonWorld.new()
	dw.net_role = "offline"
	dw.visuals = not dedicated
	world = dw
	add_child(dw)
	dw.setup_dungeon(v, roster, 1, autoplay)
	if autoplay:
		dw.log_every = 10.0
	controller = PlayerController.new()
	add_child(controller)
	controller.setup(dw, dw.player, autoplay)
	controller.dist = 9.0
	controller.pitch = 0.42
	hud.bind(dw, controller)
	dw.exit_requested.connect(func(_won: bool): _leave_dungeon())
	menu.hide_all()


var _leaving := false


func _leave_dungeon() -> void:
	var dw := world as DungeonWorld
	if dw == null or _leaving:
		return
	_leaving = true
	var v := dw.vid
	var cid: String = dw.player.class_id if dw.player != null else last_class
	var nm: String = dw.player.unit_name if dw.player != null else "You"
	_clear_fight()
	await get_tree().process_frame
	await _enter_hub(cid, false, false, nm)
	_leaving = false
	_place_at_dungeon(v)
	if _mb_in_dungeon:   # MB1: back up; the story bot goes on to Hal
		_mb_in_dungeon = false
		_mb_log("PASS back at the cave mouth; quest now '%s'" % hub.quests.current().get("goal", "DONE"))
		_farm_dev()


## Back from a dungeon: the hero stands a few metres out of its cave mouth, facing away from it.
func _place_at_dungeon(v: String) -> void:
	var dg: Dictionary = WorldData.DUNGEONS.get(v, {})
	if hub == null or hub.player == null or dg.is_empty():
		return
	for gt in hub.dungeon_gates:
		if String(gt["d"]["id"]) != String(dg["id"]):
			continue
		var vc := AreaDress.village_centre(v)
		var at := vc + Vector2(float(dg["at"][0]), float(dg["at"][1]))
		var fw := (vc + Vector2(float(dg["face"][0]), float(dg["face"][1])) - at).normalized()
		var p: Vector3 = gt["pos"] + Vector3(fw.x, 0.0, fw.y) * 5.0
		p.y = PrologueData.walk_y(p.x, p.z) if PrologueData.active() else hub.ground_y(p.x, p.z)
		hub.player.position = p
		hub.player.rotation.y = atan2(-fw.x, -fw.y)
		hub.controller.yaw = hub.player.rotation.y
		if hub.prologue != null:
			hub.prologue.start_near(p)
		gt["armed"] = true
		print("[dungeon] back at the cave mouth of %s (hub-local %s)" % [dg["name"], p.snapped(Vector3.ONE * 0.1)])
		return
	push_warning("dungeon: no cave mouth for %s in this world" % v)


func _make_world(role: String, roster: Array, local_peer: int, autoplay: bool) -> void:
	_clear_fight()
	if preview:
		preview.visible = false
	world = RaidWorld.new()
	world.net_role = role
	world.visuals = not dedicated
	add_child(world)
	world.setup_roster(roster, local_peer, autoplay)
	if dedicated or world.player == null:
		return
	controller = PlayerController.new()
	add_child(controller)
	controller.setup(world, world.player, autoplay)
	hud.bind(world, controller)
	menu.hide_all()


## Dedicated server: a war party's leader starts (or retries) its raid. Each party gets its own world.
func server_start_raid(party_id: int, roster: Array) -> RaidWorld:
	var w := RaidWorld.new()
	w.net_role = "server"
	w.visuals = false
	w.party_id = party_id
	add_child(w)
	w.setup_roster(roster, 0, false)
	raids.append(w)
	print("[realm] raid for party %d: %d players, %d raids running" % [party_id,
		roster.filter(func(r): return int(r["peer"]) != 0).size(), raids.size()])
	return w


func server_end_raid(w: RaidWorld) -> void:
	raids.erase(w)
	w.queue_free()


var _last_realm_log := ""


## Dedicated server: one line whenever the realm's parties change.
func log_realm(players: Dictionary, parties: Dictionary) -> void:
	var line: Array = []
	for pid in parties:
		var party: Dictionary = parties[pid]
		var seats: Array = []
		for sl in party["slots"]:
			var p := int(sl["peer"])
			seats.append("%s=%s" % [sl["class"], players[p]["name"] if players.has(p) else ("bot" if sl["bot"] else "-")])
		line.append("#%d%s[%s]" % [pid, " (raid)" if party["in_raid"] else "", ", ".join(seats)])
	var text := "%d online · %s" % [players.size(), "  ".join(line) if not line.is_empty() else "no parties"]
	if text != _last_realm_log:
		_last_realm_log = text
		print("[realm] ", text)


func _client_raid_started(roster: Array) -> void:
	var mine := roster.filter(func(r): return int(r["peer"]) == Net.my_id())
	if mine.is_empty():
		return  # not in this raid
	_make_world("client", roster, Net.my_id(), false)


func return_to_lobby() -> void:
	_clear_fight()
	if dedicated:
		return
	if Net.is_net() and Net.logged_in:
		_enter_online_hub()
		return
	_show_menu_scene()
	menu.show_screen("chars")


func world_peer_left(w: RaidWorld, peer: int) -> void:
	var u := w.unit_of_peer(peer)
	if u != null:
		u.owner_peer = 0
		u.set_meta("player_name", u.unit_name)
		u.unit_name += " (bot)"
		if u.nameplate:
			u.nameplate.text = u.unit_name
		u.brain = BotBrain.new(u, w, float(u.get_meta("side", 1.0)))


## Server: a player who dropped out takes their hero back from the bot. Returns the roster the
## client needs to rebuild the raid (snapshots then fill in positions, health and auras).
func world_peer_rejoined(w: RaidWorld, peer: int, slot: int, player_name: String) -> Array:
	var u := w.unit_by_id(slot)
	if u != null:
		u.owner_peer = peer
		u.brain = null
		u.unit_name = player_name
		if u.nameplate:
			u.nameplate.text = u.unit_name
	var roster: Array = []
	for p in w.party_all():
		roster.append({"class": p.class_id, "peer": p.owner_peer, "name": p.unit_name})
	return roster


func _connect_realm(address: String, port: int) -> void:
	var err := Net.connect_realm(address, port)
	if err != "":
		menu.auth_failed(err)


func _on_auth(ok: bool, message: String) -> void:
	if dedicated:
		return
	if ok:
		# Character select (the realm sends the roster right after). If our party's raid is still running
		# the realm follows up with a rejoin offer, which replaces this screen.
		menu.show_online_chars()
	else:
		menu.auth_failed(message)


func _logout() -> void:
	Net.leave()
	_clear_fight()
	_show_menu_scene()
	menu.offline = false
	menu.show_screen("login")


func _on_disconnected(reason: String) -> void:
	var was_raiding := world != null and world.net_role == "client" and not world.finished
	_clear_fight()
	if dedicated:
		return
	_show_menu_scene()
	if was_raiding:
		reason += "\nA bot is holding your spot — reconnect and log in to rejoin the raid."
	menu.auth_failed(reason)


## Esc menu > Surrender: offline it ends the attempt; in a party it calls (or answers) a vote.
func _on_surrender() -> void:
	if world is DungeonWorld:
		_leave_dungeon()
		return
	if Net.is_net():
		Net.request("surrender")
	else:
		_back_to_menu()


func _quit_game() -> void:
	_save_offline_pos()
	Net.leave()  # tell the realm right away so a bot takes over our hero
	get_tree().quit()


func _on_retry() -> void:
	if Net.is_net():
		Net.request("retry")
	else:
		_start_solo(last_class, last_auto)


func _back_to_menu() -> void:
	if world is DungeonWorld:
		_leave_dungeon()
		return
	_clear_fight()
	# Offline, after the dragon: back into the world where the hero stood when it left
	if menu.offline and _playing != "":
		for h in menu.chars:
			if String(h["name"]) == _playing:
				_play_hero(h, last_auto)
				return
	_show_menu_scene()
	menu.show_screen("chars")


## Put the hero where it last stood ([x, y, z, facing], hub-local), if that is still dry, walkable ground.
func _place_saved(pos: Array) -> void:
	if hub != null and hub.player != null and hub.prologue != null and not hub.online:
		var bs := hub.prologue.bound_spot()   # (a bound village well beats where the hero last stood)
		if bs.x < INF:
			hub.player.position = bs
			var c: Vector2 = hub.prologue.layout["villages"][hub.prologue.bound_index()]["centre"]
			hub.player.rotation.y = atan2(-(c.x - bs.x), -(c.y - bs.z))
			if hub.controller != null:
				hub.controller.yaw = hub.player.rotation.y
			hub.prologue.start_near(bs)
			return
	if pos.size() < 4 or hub == null or hub.player == null:
		return
	var p := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
	if PrologueData.active() and not PrologueData.walkable(p.x, p.z):
		return
	if hub.terrain_ground:
		p.y = hub.ground_y(p.x, p.z)
	hub.player.position = p
	hub.player.rotation.y = float(pos[3])
	if hub.controller != null:
		hub.controller.yaw = float(pos[3])


## Offline: keep where the hero stands (client.cfg), every few seconds and whenever it leaves the world.
const POS_SAVE_EVERY := 5.0
var _pos_save_t := POS_SAVE_EVERY


func _save_offline_pos() -> void:
	if hub == null or hub.online or not hub.loaded or hub.player == null or not menu.offline:
		return
	var p := hub.player.position
	menu.set_offline_pos(hub.player.unit_name, [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01),
		snappedf(hub.player.rotation.y, 0.001)])


func _show_menu_scene() -> void:
	if menu_camera:
		menu_camera.make_current()
	if preview:
		preview.visible = true


# ------------------------------------------------------------------ menu backdrop: the dragon, and your hero

const HERO_STAGE := Vector3(0, 0, 15.5)   # where the chosen hero stands, in front of the sleeping dragon
var _menu_hero: Unit
var _menu_hero_cid := ""
var _preview_want := {}      # the menu hero waiting for its model files: {cid, look, paths}
var _cam_tw: Tween


## Stand a hero of this class on the stage (character select and create); "" clears it.
## The hero standing in the menu. Its model files load on worker threads first (_process builds it once
## they are in), so switching class, race or body never freezes the menu.
func _set_preview_hero(cid: String) -> void:
	var look: Dictionary = menu.preview_look() if cid != "" else {}
	var key := cid + "|" + Races.encode(look)
	if key == _menu_hero_cid and (is_instance_valid(_menu_hero) or not _preview_want.is_empty()):
		return
	_menu_hero_cid = key
	if cid == "" or not GameData.CLASSES.has(cid):
		_preview_want = {}
		_build_preview_hero("", {})
		return
	var paths := HeroRig.assets_for(cid, {}, look)
	CharModel.request(paths)
	_preview_want = {"cid": cid, "look": look, "paths": paths}
	_poll_preview_hero()


func _poll_preview_hero() -> void:
	if _preview_want.is_empty() or not CharModel.loaded(_preview_want["paths"]):
		return
	var w := _preview_want
	_preview_want = {}
	_build_preview_hero(w["cid"], w["look"])


## The create screen's build slider: reshape the standing hero (no rebuild while dragging).
func _preview_weight(w: float) -> void:
	if not is_instance_valid(_menu_hero) or not (_menu_hero.model is HeroRig):
		return
	var hr := _menu_hero.model as HeroRig
	if hr.cm != null:
		hr.cm.set_weight(w)
	_menu_hero.appearance = menu.preview_look()
	_menu_hero_cid = _menu_hero_cid.get_slice("|", 0) + "|" + Races.encode(_menu_hero.appearance)


func _build_preview_hero(cid: String, look: Dictionary) -> void:
	# (sparkles for a new class, race or body; not for each new hair colour)
	var same_hero := is_instance_valid(_menu_hero) and _menu_hero.class_id == cid \
		and String(_menu_hero.appearance.get("race", "")) == String(look.get("race", "")) \
		and String(_menu_hero.appearance.get("sex", "")) == String(look.get("sex", ""))
	if is_instance_valid(_menu_hero):
		_menu_hero.queue_free()
	_menu_hero = null
	if cid == "" or not GameData.CLASSES.has(cid):
		return
	_menu_hero = Unit.new()
	_menu_hero.appearance = look
	_menu_hero.name = "MenuHero"
	add_child(_menu_hero)
	_menu_hero.setup_class(cid, "")
	if _menu_hero.nameplate:
		_menu_hero.nameplate.visible = false
	_menu_hero.position = HERO_STAGE
	_menu_hero.rotation.y = PI + 0.4   # (facing the camera, turned a little toward the roster)
	if not same_hero:
		Vfx.sparkles(self, HERO_STAGE + Vector3(0, 1.0, 0), GameData.CLASSES[cid]["color"], 0.6, 16)


## Frame the menu camera: "login" on the dragon, "hero" on the hero's stage (the roster panel is on the
## right, so the hero stands left of centre).
func _menu_view(view: String) -> void:
	if menu_camera == null or view == "":
		return
	var pos := Vector3(20, 11, 30)
	var look := Vector3(0, 4, 0)
	if view == "hero":
		pos = HERO_STAGE + Vector3(1.6, 1.45, 5.2)
		look = HERO_STAGE + Vector3(1.15, 1.15, 0)
	elif view == "hero_close":     # (the create screen's Appearance tab: the hero larger, left of the panel)
		pos = HERO_STAGE + Vector3(0.75, 1.45, 3.0)
		look = HERO_STAGE + Vector3(0.5, 1.12, 0)
	if _cam_tw != null:
		_cam_tw.kill()
	var from := menu_camera.global_transform
	var to := Transform3D(Basis(), pos).looking_at(look)
	if from.origin.distance_to(pos) < 0.05:
		return
	_cam_tw = create_tween()
	_cam_tw.tween_method(func(f: float): menu_camera.global_transform = from.interpolate_with(to, f), 0.0, 1.0, 0.9) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _clear_fight() -> void:
	_save_offline_pos()      # (leaving the world, or off to a raid: the hero comes back here)
	_set_preview_hero("")   # (character select stands it again when it shows)
	if hub:
		hub.queue_free()
		hub = null
	if controller:
		controller.queue_free()
		controller = null
	if world:
		world.queue_free()
		world = null
	if hud:
		hud.clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _start_dedicated() -> void:
	dedicated = true
	Engine.max_fps = 60
	var port := int(_args.get("port", str(Net.DEFAULT_PORT)))
	var err := Net.host(port)
	if err != "":
		printerr(err)
		get_tree().quit(1)
		return
	print("Emberfall dedicated server listening on port %d" % port)
	print("LAN addresses: ", ", ".join(Net.local_addresses()))
	Net.chat_received.connect(func(f: String, t: String, _c: Color): print("[chat] %s: %s" % [f, t]))


# ------------------------------------------------------------------ bench

## Dev: --bench[=<seconds>] (with --prologue=<class> --at=<place>): wait BENCH_WARM s after the world has loaded,
## sample every frame for <seconds> (default 15), print one [bench] line (avg / 1%-low fps, frame ms, draws,
## objects, tris, process ms, nodes) and quit. Engine.max_fps and vsync are lifted so 60 Hz caps nothing.
const BENCH_WARM := 8.0
var _bench := {}


func _bench_tick(delta: float) -> void:
	if _bench.is_empty():
		Engine.max_fps = 0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)   # (else 60 Hz caps it)
		_bench = {"t": -BENCH_WARM, "ms": [], "draws": 0, "objs": 0, "tris": 0, "proc": 0.0, "n": 0, "rcpu": 0.0, "rgpu": 0.0}
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if hub != null and hub.prologue != null and hub.prologue.pending() > 0:
		_bench["t"] = -BENCH_WARM   # (the warm-up starts once every village is built)
		return
	_bench["t"] = float(_bench["t"]) + delta
	if float(_bench["t"]) < 0.0:
		return
	(_bench["ms"] as Array).append(delta * 1000.0)
	_bench["draws"] = int(_bench["draws"]) + RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	_bench["objs"] = int(_bench["objs"]) + RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
	_bench["tris"] = int(_bench["tris"]) + RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	_bench["proc"] = float(_bench["proc"]) + Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	_bench["rcpu"] = float(_bench["rcpu"]) + RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()) \
		+ RenderingServer.get_frame_setup_time_cpu()
	_bench["rgpu"] = float(_bench["rgpu"]) + RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	_bench["n"] = int(_bench["n"]) + 1
	var dur := float(_args["bench"]) if String(_args["bench"]) != "true" else 15.0
	if float(_bench["t"]) < dur:
		return
	if _args.has("benchcpu") and not _bench.has("cpu_done"):
		_bench_cpu_tick(delta)
		return
	var ms: Array = _bench["ms"]
	var n := int(_bench["n"])
	var total := 0.0
	for m in ms:
		total += float(m)
	ms.sort()
	var worst: Array = ms.slice(int(ms.size() * 0.99))
	var wt := 0.0
	for m in worst:
		wt += float(m)
	print("[bench] %s fps avg %.1f low1%% %.1f | frame %.2fms | draws %d objects %d tris %dk | process %.2fms | render cpu %.2fms gpu %.2fms | nodes %d" % [
		String(_args.get("at", "?")), 1000.0 * n / total, 1000.0 * worst.size() / maxf(wt, 0.001), total / n,
		int(_bench["draws"]) / n, int(_bench["objs"]) / n, int(_bench["tris"]) / n / 1000, float(_bench["proc"]) / n,
		float(_bench["rcpu"]) / n, float(_bench["rgpu"]) / n, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
	get_tree().quit()


## Dev: --benchcpu (with --bench): after the bench, pause the processing nodes of one script at a time
## (PROCESS_MODE_DISABLED for 2 s) and print how much each one's _process / _physics_process costs a frame.
## Run it GPU-light (--gfx=low --scale=0.5) so the frame time follows the main thread.
func _bench_cpu_tick(delta: float) -> void:
	if not _bench.has("groups"):
		var groups := {}
		for n in hub.find_children("*", "", true, false):
			if n.get_script() != null and (n.is_processing() or n.is_physics_processing()):
				var k := String((n.get_script() as Script).resource_path.get_file())
				if not groups.has(k):
					groups[k] = []
				groups[k].append(n)
		groups["(hub_world itself)"] = [hub]
		_bench["groups"] = groups
		_bench["keys"] = groups.keys()
		_bench["gi"] = -1
		_bench["gt"] = 99.0
		_bench["res"] = []
	var keys: Array = _bench["keys"]
	var groups: Dictionary = _bench["groups"]
	_bench["gt"] = float(_bench["gt"]) + delta
	if float(_bench["gt"]) > 0.4:
		_bench["gacc"] = float(_bench.get("gacc", 0.0)) + delta * 1000.0
		_bench["gn"] = int(_bench.get("gn", 0)) + 1
	if float(_bench["gt"]) < 2.4:
		return
	var gi := int(_bench["gi"])
	var avg := float(_bench.get("gacc", 0.0)) / maxf(float(_bench.get("gn", 1)), 1.0)
	if gi == -1:
		_bench["base"] = avg
	elif gi < keys.size():
		(_bench["res"] as Array).append([float(_bench["base"]) - avg, keys[gi], (groups[keys[gi]] as Array).size()])
		for n in groups[keys[gi]]:
			if is_instance_valid(n):
				(n as Node).process_mode = Node.PROCESS_MODE_INHERIT
	gi += 1
	_bench["gi"] = gi
	_bench["gt"] = 0.0
	_bench["gacc"] = 0.0
	_bench["gn"] = 0
	if gi < keys.size():
		for n in groups[keys[gi]]:
			if is_instance_valid(n) and n != hub:
				(n as Node).process_mode = Node.PROCESS_MODE_DISABLED
			elif n == hub:
				hub.set_process(false)
				hub.set_physics_process(false)
		return
	hub.set_process(true)
	hub.set_physics_process(true)
	var res: Array = _bench["res"]
	res.sort_custom(func(a, b): return a[0] > b[0])
	print("[benchcpu] base frame %.2f ms" % float(_bench["base"]))
	for r in res.slice(0, 15):
		print("[benchcpu] %6.2f ms  %s (%d nodes)" % [r[0], r[1], r[2]])
	_bench["cpu_done"] = true
	get_tree().quit()


# ------------------------------------------------------------------ loop

var _shot_path := ""
var _shot_at := 0.0
var _shot_i := 0
var _hero_cam: Camera3D
var _hero_cam_off := Vector3.ZERO
var _orbit := {}            # dev --orbit: centre, radius, height, speed, angle
var _orbit_cam: Camera3D
var _cleaned := false
var arena_scenery: Node3D   # the raid arena's floor, lava, pillars, rocks and volcanoes (hidden in the open world)
var _clock := 0.0
var _debug_t := 0.0


func _process(delta: float) -> void:
	_poll_preview_hero()
	if arena_scenery != null:
		arena_scenery.visible = hub == null and not (world is DungeonWorld)   # (the raid arena and its volcanoes: not in the open world or a cave)
	_pos_save_t -= delta
	if _pos_save_t <= 0.0:
		_pos_save_t = POS_SAVE_EVERY
		_save_offline_pos()
	if hub != null and hub.loaded:
		hub.ui_blocked = menu.visible
		hud.set_training_visible(not menu.visible)   # (the skill bar always shows in the open world)
	if world != null and not (hud != null and hud.menu_open and not Net.is_net()):
		world.tick(minf(delta, 0.1))  # the Esc menu pauses offline practice
	for w in raids:
		w.tick(minf(delta, 0.1))
	_clock += delta
	if _args.has("netdebug") and world != null:
		_debug_t -= delta
		if _debug_t <= 0.0:
			_debug_t = 2.0
			print("[%s] t=%.1f boss=%.1f%% units=%d hazards=%d started=%s ping=%d menu=%s" % [world.net_role, world.fight_time,
				world.boss.hp_pct() * 100.0, world.units.size(), world.hazards.size(), world.started, Net.latency_ms(),
				menu.visible if menu else false])
	if _args.has("perf"):
		# Dev: --perf prints frame rate and render load every 2 s
		_debug_t -= delta
		if _debug_t <= 0.0:
			_debug_t = 2.0
			# (to tell GPU-bound from CPU-bound, compare --resolution 1600x900 with 640x360: Metal reports no
			# GPU time here)
			print("[perf] fps=%d draws=%d tris=%dk objects=%d scale=%.2f %s | process=%.1fms physics=%.1fms nodes=%d vram=%dMB" % [
				Engine.get_frames_per_second(),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
				get_window().scaling_3d_scale, RenderingServer.get_current_rendering_driver_name(),
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
				int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)])
	if _args.has("bench") and ((hub != null and hub.loaded) or (world is DungeonWorld and _clock > 4.0)):   # (dungeon: after it settles)
		_bench_tick(delta)
	if _args.has("quit-at") and _clock >= float(_args["quit-at"]):
		get_tree().quit()
	if _args.has("clean") and hub != null and hub.loaded and not _cleaned:   # (dev: no UI, for clips)
		_cleaned = true
		for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
			(n as CanvasLayer).visible = false
		if hub.player != null and hub.player.nameplate != null:
			hub.player.nameplate.visible = false
		print("[movie] clean from frame %d" % Engine.get_frames_drawn())
	if _orbit_cam != null and hub != null:
		_orbit["a"] = float(_orbit["a"]) + float(_orbit["speed"]) * delta
		var c: Vector2 = _orbit["c"]
		var gy := PrologueData.height(c.x, c.y)
		var q := c + Vector2(cos(_orbit["a"]), sin(_orbit["a"])) * float(_orbit["r"])
		_orbit_cam.global_position = hub.to_global(Vector3(q.x, gy + float(_orbit["h"]), q.y))
		_orbit_cam.look_at(hub.to_global(Vector3(c.x, gy + float(_orbit["up"]), c.y)))
	if _hero_cam != null and hub != null and hub.player != null:
		# Dev: --herocam=x,y,z keeps a fixed camera at that offset from the hero
		var hp: Vector3 = hub.player.global_position
		_hero_cam.global_position = hp + _hero_cam_off
		_hero_cam.look_at(hp + Vector3(0, 1.1, 0))
	if _shot_path != "" and hub != null and not hub.loaded:
		_shot_at = maxf(_shot_at, _clock + float(_args.get("shot-after-load", "3")))   # (shots wait for the world)
	if _shot_path != "" and _clock >= _shot_at:
		var n := int(_args.get("shots", "1"))
		var path := _shot_path
		if n > 1:
			path = _shot_path.replace(".png", "_%02d.png" % _shot_i)
		get_viewport().get_texture().get_image().save_png(path)
		print("Saved screenshot ", path)
		_shot_i += 1
		_shot_at += float(_args.get("shot-every", "0.05"))
		if _shot_i >= n:
			get_tree().quit()


## Dev flags: --hub=<class> [--hubwalk] | --autostart=<class> [--autoplay] [--zoom=6] [--fxtest=<skill>] [--speed=4]
## [--screenshot=<file> --shot-at=<sec> [--shots=N --shot-every=<sec>]] [--herocam=x,y,z] [--autojoin=<ip> ...] [--menu=<screen>] [--netdebug] [--quit-at=<sec>]
## Dev: --hubwalk[=<delay>] walks the hero up the road and through the portal; --hubcircle walks laps.
func _hub_dev() -> void:
	if hub == null:
		return
	if _args.has("campitch"):   # Dev: --campitch=<rad> [--camyaw=<rad>] starts the camera at that angle (screenshots)
		hub.controller.pitch = float(_args["campitch"])
		hub.controller.yaw = float(_args.get("camyaw", str(hub.controller.yaw)))
		hub.controller.dist = float(_args.get("camdist", str(hub.controller.dist)))
	if _args.has("hubwalk"):
		var delay := float(_args["hubwalk"]) if _args["hubwalk"] != "true" else 1.0
		hub.create_tween().tween_property(hub.player, "position", Vector3(0, 0, -0.8), 3.0).set_delay(delay)
	if _args.has("hubtrain") and _args["hubtrain"] != "true":
		# Dev: --hubtrain=<skill_id>: stand next to the middle dummy with full resources and repeat one skill
		var h2 := hub
		var aid: String = _args["hubtrain"]
		var dm: Unit = h2.dummies[1]["unit"]
		h2.player.position = dm.position + Vector3(-2.5, 0, 0)
		h2.player.rotation.y = -PI / 2.0
		h2.controller.yaw = -PI / 2.0 + 0.5
		h2.controller.pitch = 0.4
		h2.controller.dist = 9.0
		h2.controller.set_target(dm)
		var t2 := Timer.new()
		t2.wait_time = 0.5
		t2.autostart = true
		h2.add_child(t2)
		t2.timeout.connect(func():
			h2.player.resource = h2.player.max_resource
			var err := h2.player.use_ability(aid, dm, dm.position)
			if err != "" and err != "Not ready yet" and err != "GCD":
				print("[train] %s: %s" % [aid, err]))
	elif _args.has("hubtrain"):
		# Dev: stand in the training yard, target the middle dummy and keep using skills
		var h := hub
		h.player.position = HubWorld.YARD + Vector3(-9, 0, 0)
		h.player.rotation.y = -PI / 2.0
		h.controller.yaw = -PI / 2.0
		h.controller.pitch = 0.35
		var t := Timer.new()
		t.wait_time = 0.7
		t.autostart = true
		h.add_child(t)
		var i := [0]
		t.timeout.connect(func():
			var dummy: Unit = h.dummies[1]["unit"]
			var cam := h.controller.camera
			var spot := cam.unproject_position(dummy.global_position + Vector3(0, 1.0, 0))
			if h.player.target == null:
				h.controller._pick(spot)  # the same path as a left-click on the dummy
				print("[train] click at %s -> target %s" % [spot, h.player.target.unit_name if h.player.target else "none"])
			h.controller.use_slot(i[0] % h.player.ability_ids.size())
			if h.controller.ground_aid != "":
				var g: Vector3 = h.controller._mouse_ground(cam.unproject_position(dummy.global_position))
				print("[train] ground aim %s, dummy at %s" % [g.snapped(Vector3.ONE * 0.1), dummy.position])
				h.controller._cast_ground(g)
			i[0] += 1)
	if _args.has("swapat"):
		# Dev: --swapat=<sec>[:class] swaps the hero mid-fight (Change Hero), e.g. with dots still ticking
		var parts: PackedStringArray = String(_args["swapat"]).split(":")
		var h3 := hub
		get_tree().create_timer(float(parts[0])).timeout.connect(func():
			if is_instance_valid(h3):
				h3.set_player_class(parts[1] if parts.size() > 1 else "warden"))
	if _args.has("at") and String(_args["at"]).contains(","):
		# Dev: --at=x,z puts the hero at that spot of the open world (hub-local metres)
		var xz: PackedStringArray = String(_args["at"]).split(",")
		hub.player.position = Vector3(float(xz[0]), 0, float(xz[1]))
	if _args.has("walkup"):
		# Dev: --walkup[=<speed>] walks the hero up the hill from second 11 (or down: a negative speed);
		# --walkcam=<radians> turns the camera round him (default: from the side)
		var hw := hub
		var spd := float(_args["walkup"]) if _args["walkup"] != "true" else GameData.MOVE_SPEED
		var dir := [Vector2.ZERO]
		get_tree().process_frame.connect(func():
			if hub != hw or not is_instance_valid(hw) or _clock < 11.0:
				return
			var p := hw.player.position
			if dir[0] == Vector2.ZERO:   # (pick the slope's direction once, at the start)
				var e := 1.0
				var gx := WorldTerrain.height(p.x + e, p.z) - WorldTerrain.height(p.x - e, p.z)
				var gz := WorldTerrain.height(p.x, p.z + e) - WorldTerrain.height(p.x, p.z - e)
				dir[0] = Vector2(gx, gz).normalized() * signf(spd) if Vector2(gx, gz).length() > 0.001 else Vector2(0, -1)
			var step: Vector2 = dir[0] * absf(spd) * get_process_delta_time()
			hw.player.position.x += step.x
			hw.player.position.z += step.y
			hw.player.rotation.y = atan2(-dir[0].x, -dir[0].y)
			hw.controller.yaw = hw.player.rotation.y + float(_args.get("walkcam", "1.57"))   # (side view)
			hw.controller.pitch = 0.12
			hw.controller.dist = float(_args.get("walkdist", "6")))
	if _args.has("hubcircle"):
		var h := hub
		h.create_tween().tween_method(func(ang: float):
			var p := Vector3(cos(ang) * 16.0, 0, sin(ang) * 16.0 + 4.0)
			h.player.rotation.y = atan2(-(p.x - h.player.position.x), -(p.z - h.player.position.z))
			h.player.position = p, 0.0, 0.35 * 120.0, 120.0)


func _prologue_dev() -> void:
	var h := hub
	if h.prologue == null:
		push_warning("prologue: not baked (run scripts/procgen/dev/bake_prologue.gd)")
		return
	var L := PrologueData.layout
	if _args.has("dgfind"):
		# Dev: --dgfind=<sec>: presses the open dungeon panel's "Find group" at that second (screenshots)
		get_tree().create_timer(float(_args["dgfind"])).timeout.connect(func():
			if is_instance_valid(h) and h.dungeon_ui.is_open():
				h.dungeon_ui._on_find())
	if _args.has("dgenter"):
		# Dev: --dgenter=<sec>: at that second the first dungeon's panel (opened if the hero isn't at its door) gets a
		#   bot-filled group and presses "Enter dungeon"
		get_tree().create_timer(float(_args["dgenter"])).timeout.connect(func():
			if not is_instance_valid(h) or h.dungeon_gates.is_empty():
				return
			DungeonPanel.dev_unlock = true
			if not h.dungeon_ui.is_open():
				h.dungeon_ui.open(h.dungeon_gates[0]["d"])
			h.dungeon_ui.seats = DungeonPanel.fill_bots(h.dungeon_ui.seats)
			print("[dungeon] dev: Enter from the panel")
			h.dungeon_ui._on_enter())
	if _args.has("bindwell"):
		# Dev: --bindwell=<village id>: after 3 s the hero stands 3 m from that well and clicks it (a temp cfg)
		HeroProgress.path = "user://bindwell_dev.cfg"
		HeroProgress.select("Bindtest")
		get_tree().create_timer(3.0).timeout.connect(func():
			for k in L["villages"].size():
				if String(L["villages"][k]["id"]) == String(_args["bindwell"]) and is_instance_valid(h):
					var wc: Vector2 = L["villages"][k]["centre"] + Vector2(3, 0)
					h.player.position = Vector3(wc.x, PrologueData.walk_y(wc.x, wc.y), wc.y)
					h.player.position.x += 17.0   # (20 m out: "Too far", nothing bound)
					HeroProgress.path = "user://bindwell_dev_far.cfg"
					h.prologue.bind_well(k)
					print("[bindwell] far: bound=", h.prologue.bound_id(), " respawn=", h.prologue.respawn_point())
					HeroProgress.path = "user://bindwell_dev.cfg"
					h.player.position.x -= 17.0
					h.prologue.bind_well(k)
					h.player.position = Vector3.ZERO
					print("[bindwell] near: bound=", h.prologue.bound_id(), " respawn=", h.prologue.respawn_point(), " well=", wc))
	if _args.has("at"):
		var at := String(_args["at"])
		var q := Vector2.INF
		for v in L["villages"]:
			if String(v["id"]) == at:
				q = (v["centre"] as Vector2) + Vector2(4, 6)
		if at.begins_with("lookout") and L["lookouts"].size() > int(at.substr(7)):
			var lk: Dictionary = L["lookouts"][int(at.substr(7))]
			q = (lk["at"] as Vector2) + (lk["face"] as Vector2) * 2.0
		if at == "bridge" and not L["bridges"].is_empty():
			q = (L["bridges"][0]["a"] as Vector2) - ((L["bridges"][0]["b"] - L["bridges"][0]["a"]) as Vector2).normalized() * 6.0
		if at == "ford" and not L["fords"].is_empty():
			q = (L["fords"][0]["at"] as Vector2) - (L["fords"][0]["dir"] as Vector2) * 9.0
		if at == "huts" and not L["huts"].is_empty():
			q = (L["huts"][0]["at"] as Vector2) + Vector2(0, 9)
		if at == "wade" and not L["fords"].is_empty():   # (dev) wade across the ford beside its stones
			var fd: Vector2 = L["fords"][0]["dir"]
			var fq: Vector2 = (L["fords"][0]["at"] as Vector2) + Vector2(-fd.y, fd.x) * 3.0
			q = fq - fd * 5.0
			var to := fq + fd * 5.0
			h.player.rotation.y = atan2(-fd.x, -fd.y)
			var spd := float(_args.get("wade-speed", str(GameData.MOVE_SPEED)))   # (back and forth, for ever)
			var a3 := Vector3(q.x, PrologueData.walk_y(q.x, q.y), q.y)
			var b3 := Vector3(to.x, PrologueData.walk_y(to.x, to.y), to.y)
			var tw := h.create_tween().set_loops()
			tw.tween_interval(float(_args.get("wade-delay", "6")))
			tw.tween_property(h.player, "position", b3, 10.0 / spd)
			tw.tween_property(h.player, "position", a3, 10.0 / spd)
		if q.x < INF:
			h.player.position = Vector3(q.x, PrologueData.walk_y(q.x, q.y), q.y)
			h.prologue.start_near(h.player.position)
	if _args.has("orb"):   # (dev) start as the debug orb, high over the start
		h.debug_toggle("orb")
		h.player.position.y += 30.0
		h.controller.pitch = 0.5
	if _args.has("walkshot"):
		_walk_shot(String(_args["walkshot"]))
		return
	if not _args.has("prologuebot"):
		return
	# The route: each leg from a village square along its trunk road to the next square (or the causeway)
	var legs: Array = []   # [name, PackedVector2Array]
	var ends: Array = []
	for v in L["villages"]:
		ends.append([String(v["name"]), v["centre"]])
	ends.append(["the causeway", L["foot"]])
	for k in ends.size() - 1:
		var pts := PackedVector2Array([ends[k][1]])
		for r in L["roads"]:   # (the trunk road that starts at this leg's village; the bake has no "leg" key)
			if String(r["kind"]) != "trunk" or (r["pts"] as PackedVector2Array).is_empty():
				continue
			var p0: Vector2 = (r["pts"] as PackedVector2Array)[0]
			var nearest := 0
			for j in ends.size() - 1:
				if p0.distance_to(ends[j][1]) < p0.distance_to(ends[nearest][1]):
					nearest = j
			if nearest == k:
				pts.append_array(r["pts"])
		pts.append(ends[k + 1][1])
		legs.append(["%s → %s" % [ends[k][0], ends[k + 1][0]], pts])
	var c0: Vector2 = ends[0][1]
	h.player.position = Vector3(c0.x, PrologueData.walk_y(c0.x, c0.y), c0.y)
	h.prologue.start_near(h.player.position)
	var shots := String(_args.get("pshots", ""))
	var sights: Array = []   # [name, Vector2]: screenshot once when the bot comes this close
	for b in L["huts"]:
		sights.append(["hut", b["at"]])
	for b in L["bridges"]:
		sights.append(["bridge", b["a"]])
	for f in L["fords"]:
		sights.append(["ford", f["at"]])
	for v in L["villages"]:
		sights.append([String(v["id"]), v["centre"]])
	var st := {"leg": 0, "i": 0, "t": 0.0, "leg_t": 0.0, "last": h.player.position, "still": 0.0, "frames": 0,
		"ft": 0.0, "stuck": 0, "worst": 0.0, "wait": 4.0}
	get_tree().process_frame.connect(func():
		if hub != h or not is_instance_valid(h) or int(st["leg"]) >= legs.size():
			return
		var d := get_process_delta_time()
		if float(st["wait"]) > 0.0:   # (let the first village appear)
			st["wait"] = float(st["wait"]) - d
			return
		st["t"] = float(st["t"]) + d
		st["leg_t"] = float(st["leg_t"]) + d
		st["frames"] = int(st["frames"]) + 1
		var now := Time.get_ticks_usec() / 1e6
		var real := now - float(st.get("now", now))
		st["now"] = now
		st["ft"] = float(st["ft"]) + real
		st["worst"] = maxf(float(st["worst"]), real)
		var pl := h.player
		var pts: PackedVector2Array = legs[int(st["leg"])][1]
		var here := Vector2(pl.position.x, pl.position.z)
		var i := int(st["i"])
		while i < pts.size() - 1 and here.distance_to(pts[i]) < 3.0:
			i += 1
		st["i"] = i
		pl.move_toward_point(Vector3(pts[i].x, pl.position.y, pts[i].y), d, GameData.MOVE_SPEED)
		for sg in sights.duplicate():
			if here.distance_to(sg[1]) < (14.0 if sg[0] in ["hut", "bridge", "ford"] else 40.0):
				sights.erase(sg)
				if shots != "":
					var img := get_viewport().get_texture().get_image()
					img.save_png(shots.path_join("prologue_%s.png" % sg[0]))
					print("[pbot] screenshot %s" % sg[0])
		# Stuck: barely moved for 3 s
		if pl.position.distance_to(st["last"]) < 1.0:
			st["still"] = float(st["still"]) + d
			if float(st["still"]) > 3.0:
				st["stuck"] = int(st["stuck"]) + 1
				print("[pbot] stuck at %s (leg %s)" % [str(pl.position.snapped(Vector3.ONE)), legs[int(st["leg"])][0]])
				st["i"] = mini(i + 3, pts.size() - 1)
				st["still"] = 0.0
				st["last"] = pl.position
		else:
			st["still"] = 0.0
			st["last"] = pl.position
		if i >= pts.size() - 1 and here.distance_to(pts[pts.size() - 1]) < 6.0:
			var fps := float(st["frames"]) / maxf(float(st["ft"]), 0.001)
			print("[pbot] %s: %.1f min walked (%.0f fps, worst frame %.0f ms)" % [legs[int(st["leg"])][0],
				float(st["leg_t"]) / 60.0, fps, float(st["worst"]) * 1000.0])
			st["leg"] = int(st["leg"]) + 1
			st["i"] = 0
			st["leg_t"] = 0.0
			st["frames"] = 0
			st["ft"] = 0.0
			st["worst"] = 0.0
			if int(st["leg"]) >= legs.size():
				print("[pbot] done: %.1f min in all, %d stuck spots" % [float(st["t"]) / 60.0, int(st["stuck"])])
				if _args.has("quit"):
					get_tree().quit())


## Dev: --walkshot=woods|village|bridge [--clean]: the hero walks a stretch of road with a smooth film
## camera (for README clips with --write-movie): deep in the dreaming woods, in along the road through
## Millbrook's square and out again, or over the stone bridge seen from beside the river.
func _walk_shot(kind: String) -> void:
	var h := hub
	var L := PrologueData.layout
	var legs: Array = []   # leg k: from village k's square along the trunk road to the next square
	var ends: Array = []
	for v in L["villages"]:
		ends.append(v["centre"])
	ends.append(L["foot"])
	for k in ends.size() - 1:
		var pts := PackedVector2Array([ends[k]])
		for r in L["roads"]:   # (the trunk road that starts at this leg's village; the bake has no "leg" key)
			if String(r["kind"]) != "trunk" or (r["pts"] as PackedVector2Array).is_empty():
				continue
			var p0: Vector2 = (r["pts"] as PackedVector2Array)[0]
			var nearest := 0
			for j in ends.size() - 1:
				if p0.distance_to(ends[j]) < p0.distance_to(ends[nearest]):
					nearest = j
			if nearest == k:
				pts.append_array(r["pts"])
		pts.append(ends[k + 1])
		legs.append(pts)
	var route := PackedVector2Array()
	var side_cam := false
	var sun_cam := false
	match kind:
		"woods":   # the stretch of road that passes closest to where a sunbeam lands: walk through it
			var best := INF
			for root in h.atmos._rays:
				var sp: SpotLight3D = null
				for ch in (root as Node3D).get_children():
					if ch is SpotLight3D:
						sp = ch
				if sp == null:
					continue
				var top: Vector3 = (root as Node3D).position
				var land := top + (-sp.basis.z).normalized() * (sp.spot_range - 6.0)
				var land2 := Vector2(land.x, land.z)
				for r in L["roads"]:   # (any road: trunk, trail, lane... the beams pour beside them)
					var leg: PackedVector2Array = r["pts"]
					if String(r["kind"]) == "square" or leg.size() < 10:
						continue
					var at := _arc_at(leg, land2)
					var q := _arc(leg, at - 1.0, at + 4.0)
					if q.is_empty():
						continue
					var dd := q[0].distance_to(land2)
					if dd < best and at > 45.0 and at < _arc_len(leg) - 25.0:
						best = dd
						route = _arc(leg, at - 45.0, at + 20.0)
			print("[walkshot] woods: a sunbeam lands %.1f m from the road (%d beams)" % [best, h.atmos._rays.size()])
		"village":   # the village street that runs most nearly toward the sun: walk into the light
			var to_sun := Basis.from_euler(Vector3(deg_to_rad(-42.0), deg_to_rad(-35.0), 0.0)).z.normalized()
			var sun2 := Vector2(to_sun.x, to_sun.z).normalized()
			var best := -2.0
			for r in L["roads"]:
				if not String(r["kind"]) in ["main", "lane"]:
					continue
				var pts: PackedVector2Array = r["pts"]
				for rev in [false, true]:
					var q := pts.duplicate()
					if rev:
						q.reverse()
					var total := _arc_len(q)
					var a := 0.0
					while a + 55.0 < total:
						var seg := _arc(q, a, a + 55.0)
						a += 10.0
						if seg.size() < 3:
							continue
						var mid := seg[seg.size() / 2]
						var inv := false
						for v in L["villages"]:   # (a daylight village: Glimmerwood's sky is a moonlit night)
							inv = inv or (mid.distance_to(v["centre"]) < VillageGen.R * 0.6 and String(v["biome"]) != "mystic" \
								and (not _args.has("walkvillage") or String(v["id"]) == _args["walkvillage"]))
						if not inv:
							continue
						var sc := (seg[seg.size() - 1] - seg[0]).normalized().dot(sun2)
						if sc > best:
							best = sc
							route = seg
			sun_cam = true
			print("[walkshot] village: street %.2f toward the sun" % best)
		"bridge":   # the road over the deep river, filmed from beside the water
			var br: Dictionary = L["bridges"][0]
			var mid: Vector2 = (Vector2(br["a"]) + Vector2(br["b"])) * 0.5
			var bd := INF
			for r in L["roads"]:
				var pts: PackedVector2Array = r["pts"]
				if String(r["kind"]) == "square" or pts.size() < 10:
					continue
				var at := _arc_at(pts, mid)
				var q := _arc(pts, at - 1.0, at + 4.0)
				if not q.is_empty() and q[0].distance_to(mid) < bd:
					bd = q[0].distance_to(mid)
					route = _arc(pts, at - 32.0, at + 28.0)
			side_cam = true
	if route.size() < 2:
		push_warning("walkshot: no route for " + kind)
		return
	var p0 := route[0]
	h.player.position = Vector3(p0.x, PrologueData.walk_y(p0.x, p0.y), p0.y)
	var cam := Camera3D.new()
	cam.fov = 70 if sun_cam else 50
	add_child(cam)
	cam.make_current()
	h.terrain.terrain.set_camera(cam)
	var st := {"i": 1, "wait": 1.2, "cam": Vector3.INF, "look": Vector3.INF}
	get_tree().process_frame.connect(func():
		if hub != h or not is_instance_valid(h) or not h.loaded:
			return
		var d := get_process_delta_time()
		var pl := h.player
		var here := Vector2(pl.position.x, pl.position.z)
		if _args.has("wsdebug") and Engine.get_frames_drawn() % 60 == 0 and h._sun != null:
			var ts := h._sun.global_basis.z.normalized()
			var wd := (route[route.size() - 1] - route[0]).normalized()
			print("[walkshot] sun elev %.0f°, azimuth vs walk %.2f" % [rad_to_deg(asin(ts.y)), Vector2(ts.x, ts.z).normalized().dot(wd)])
		var i := int(st["i"])
		while i < route.size() - 1 and here.distance_to(route[i]) < 2.5:
			i += 1
		st["i"] = i
		var dir2 := (route[mini(i, route.size() - 1)] - here).normalized()
		if dir2 == Vector2.ZERO:
			dir2 = (route[route.size() - 1] - route[0]).normalized()
		if float(st["wait"]) > 0.0:
			st["wait"] = float(st["wait"]) - d
			pl.rotation.y = atan2(-dir2.x, -dir2.y)
		elif here.distance_to(route[route.size() - 1]) > 1.5:
			pl.move_toward_point(Vector3(route[i].x, pl.position.y, route[i].y), d, GameData.MOVE_SPEED * 0.62)
		# The camera: behind and a little above (or beside the river), eased so it never jerks
		var fwd := Vector3(dir2.x, 0, dir2.y)
		var right := fwd.cross(Vector3.UP).normalized()
		var hp := h.to_global(pl.position)
		var want: Vector3
		var look: Vector3
		if sun_cam:   # low behind the hero, tilted up toward the sun: the sun inside the frame, the hero low in it
			var to_sun := h._sun.global_basis.z.normalized() if h._sun != null else Vector3(0, 0.7, 0.7)
			var elev := rad_to_deg(asin(clampf(to_sun.y, -1.0, 1.0)))
			var tilt := clampf(elev - 20.0, 8.0, 34.0)
			want = hp - fwd * 4.2 + right * 0.8 + Vector3(0, 1.4, 0)
			look = hp + fwd * 10.0 + Vector3(0, 1.4 + 10.0 * tan(deg_to_rad(tilt)), 0)
		elif side_cam:   # behind and up over the road (clear of the trees), the bridge and the water ahead
			want = hp - fwd * 8.5 + right * 3.5 + Vector3(0, 4.2, 0)
			look = hp + fwd * 7.0 + Vector3(0, -0.5, 0)
		else:
			want = hp - fwd * 6.5 + right * 1.6 + Vector3(0, 2.6, 0)
			look = hp + fwd * 5.0 + Vector3(0, 1.3, 0)
		var k := 1.0 - exp(-d * 2.2)
		st["cam"] = want if st["cam"] == Vector3.INF else (st["cam"] as Vector3).lerp(want, k)
		st["look"] = look if st["look"] == Vector3.INF else (st["look"] as Vector3).lerp(look, k)
		cam.global_position = st["cam"]
		cam.look_at(st["look"]))


static func _arc_len(pts: PackedVector2Array) -> float:
	var l := 0.0
	for k in range(1, pts.size()):
		l += pts[k].distance_to(pts[k - 1])
	return l


## Distance along pts of the point nearest q.
static func _arc_at(pts: PackedVector2Array, q: Vector2) -> float:
	var l := 0.0
	var best := 0.0
	var bd := INF
	for k in range(1, pts.size()):
		l += pts[k].distance_to(pts[k - 1])
		if pts[k].distance_to(q) < bd:
			bd = pts[k].distance_to(q)
			best = l
	return best


## The part of pts between two distances along it.
static func _arc(pts: PackedVector2Array, a: float, b: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var l := 0.0
	for k in range(1, pts.size()):
		l += pts[k].distance_to(pts[k - 1])
		if l >= a and l <= b:
			out.append(pts[k])
	return out


## MB4 (dev bot): a 1 m grid path from a to b (hub-local x/z) that walks round fences, walls and trunks as well as water.
func _fine_path(h: HubWorld, a: Vector2, b: Vector2) -> PackedVector2Array:
	var r := Rect2(a, Vector2.ZERO).expand(b).grow(10.0)
	var w := ceili(r.size.x)
	var hh := ceili(r.size.y)
	var g := AStarGrid2D.new()
	g.region = Rect2i(0, 0, w, hh)
	g.cell_size = Vector2.ONE
	g.offset = r.position
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	g.update()
	for iz in hh:
		for ix in w:
			var c := r.position + Vector2(ix, iz)
			var solid := not WorldLayout.walkable(c.x, c.y)
			if not solid:
				for bl in h._blockers_near(c):
					var s0: Vector2 = bl[0]
					var ab: Vector2 = bl[1] - s0
					var t := 0.0 if ab.length_squared() < 0.0001 else clampf((c - s0).dot(ab) / ab.length_squared(), 0.0, 1.0)
					if c.distance_to(s0 + ab * t) < float(bl[2]) + 0.6:
						solid = true
						break
			if solid:
				g.set_point_solid(Vector2i(ix, iz))
	var ca := Vector2i(clampi(roundi(a.x - r.position.x), 0, w - 1), clampi(roundi(a.y - r.position.y), 0, hh - 1))
	var cb := Vector2i(clampi(roundi(b.x - r.position.x), 0, w - 1), clampi(roundi(b.y - r.position.y), 0, hh - 1))
	g.set_point_solid(ca, false)
	g.set_point_solid(cb, false)
	return g.get_point_path(ca, cb)


## The next point to walk to on a fine fence-aware path to `look` (slot[4] path, slot[5] age); `fallback` if none.
func _bot_fine(h: HubWorld, slot: Array, pl: Unit, look: Vector2, d: float, fallback: Vector3) -> Vector3:
	var me := Vector2(pl.position.x, pl.position.z)
	var fine: PackedVector2Array = slot[4]
	slot[5] -= d
	if fine.is_empty() or slot[5] <= 0.0 or (fine[fine.size() - 1] - look).length() > 6.0:
		fine = _fine_path(h, me, look)
		slot[5] = 1.0
	while fine.size() > 1 and (fine[0] - me).length() < 1.2:
		fine.remove_at(0)
	slot[4] = fine
	return Vector3(fine[0].x, 0, fine[0].y) if fine.size() > 0 else fallback


var _mb_in_dungeon := false
var _mb_watch: Node = null

## MB1 log line: `grep "\[mb1\]"` shows the stages of a real-hero Millbrook run.
func _mb_log(m: String) -> void:
	print("[mb1] ", m)


func _farm_dev() -> void:
	var h := hub
	if _args.has("mb1") and _mb_watch != h:   # MB1: report the quest done and the level, then (--quit) end the run
		_mb_watch = h
		h.quests.quest_completed.connect(func(dd: Dictionary):
			if String(dd["id"]) != "mb_rats":
				return
			await get_tree().process_frame   # (the level is paid right after this signal)
			var lv := HeroProgress.level
			_mb_log("%s Hal paid: level %d (want 2)" % ["PASS" if lv == 2 else "FAIL", lv])
			_mb_log("RESULT %s" % ("PASS" if lv == 2 else "FAIL"))
			if _args.has("quit"):
				get_tree().quit(0 if lv == 2 else 1))
	var farm: FarmRegion = h.farm
	if farm != null and _args.get("farmstage", "") in ["leader", "saved"]:
		farm._accept_quest()
		for m in farm._wave:
			m.take_damage(1e9, "physical", h.player, "dev")
		if _args["farmstage"] == "saved":
			farm.leader.take_damage(1e9, "physical", h.player, "dev")
	if not _args.has("farmbot"):
		return
	# A crude autopilot: talk to the farmer, fight the nearest raider with every skill, walk to the Outpost;
	# then the story's quests (on the island, with no farm, straight to the quests)
	var slot := [0, 0.0, PackedVector2Array(), 0.0, PackedVector2Array(), 0.0]   # skill rotation, cooldown, route, route age
	var stuck := {"p": Vector3.INF, "t": 0.0, "n": 0}   # dev: a hero that has not moved for 5 s is reported, then nudged on
	get_tree().process_frame.connect(func():
		if hub != h or not is_instance_valid(h):
			return
		var stage: int = farm.stage if farm != null else FarmRegion.Stage.DONE
		if stage == FarmRegion.Stage.DONE and h.quests.current() == {}:
			return
		var d := get_process_delta_time()
		var pl := h.player
		var q := h.quests
		if _args.has("botlog") and fmod(_clock, 10.0) < d:
			var cs := q.current()
			var near := ""
			if String(cs.get("type", "")) == "kill":
				for t in cs["targets"]:
					var bu := q._beast(String(t))
					near += " %s@%s" % [t, bu.position.snapped(Vector3.ONE) if bu != null else "none"]
			print("[bot] t=%.0f stage=%d story=%d pos=%s hp=%d alive=%s goal=%s%s to=%s route=%d dlg=%s tobin=%s cast=%s" % [_clock, stage, q.step,
				pl.position.snapped(Vector3.ONE), pl.hp, pl.alive, cs.get("goal", ""), near, q.target_position().snapped(Vector3.ONE), (slot[2] as PackedVector2Array).size(), q._dialog_open, (q._npc("tobin").position.snapped(Vector3.ONE) if q._npc("tobin") != null else "none"), pl.is_casting()])
		if farm != null and farm._dialog.visible:
			farm._close_dialog()
		if q._dialog_open:
			q.next_page()
			return
		if not pl.alive:
			slot[2] = PackedVector2Array()
			return
		var goal := Vector3.INF
		var foe: Unit = null
		match stage:
			FarmRegion.Stage.ARRIVE, FarmRegion.Stage.SAVED:
				goal = farm.farmer.position
			FarmRegion.Stage.DONE:
				# The story: walk the roads to whoever or wherever the quest wants, talk, fight
				var tgt := q.target_position()
				if String(q.current().get("type", "")) == "collect":   # (the pickups themselves, not the quest's rough "at")
					var bestd := 1e9
					for r in h.regions:
						for pk in (r as WorldRegion)._pickups:
							var pp: Vector3 = (r as WorldRegion).position + (pk[0] as Node3D).position
							if (pk[0] as Node3D).visible and pl.position.distance_to(pp) < bestd:
								bestd = pl.position.distance_to(pp)
								tgt = Vector3(pp.x, 0, pp.z)
				if String(q.current().get("type", "")) == "kill":
					if q.current()["targets"].has("rat_king"):
						if _args.has("xpbot"):
							q.report_kill("rat_king")   # dev: the King lives in the dungeon, not in this world
						elif not _mb_in_dungeon:   # MB1: the real thing, down the gate with a bot party, King fought for real
							_mb_in_dungeon = true
							_mb_log("PASS went down: hero %s, quest at '%s'" % [HeroProgress.hero, q.current().get("goal", "")])
							var seats := DungeonPanel.fill_bots(DungeonPanel.seat([{"name": pl.unit_name, "class": pl.class_id, "bot": false, "you": true}]))
							_enter_dungeon("millbrook", DungeonPanel.roster_of(seats), true)
						return
					for t in q.current()["targets"]:
						var b := q._beast(String(t))
						if b != null and b.alive:
							foe = b
							if _args.has("xpbot"):   # dev (H6): hop to the target and one-shot it (the walk to the mill gets stuck)
								pl.position = b.position + Vector3(1.5, 0.2, 0)
								b.take_damage(1e9, "physical", pl, "dev")
							break
				elif String(q.current().get("type", "")) == "talk" and tgt != Vector3.INF and _args.has("xpbot") and pl.position.distance_to(tgt) >= 4.5:
					pl.position = tgt + Vector3(2.0, 0.5, 0)   # dev (H6): hop to the talker
					return
				elif String(q.current().get("type", "")) == "talk" and tgt != Vector3.INF and pl.position.distance_to(tgt) < 4.5:
					q.talk()
					return
				for r in h.regions:   # fight back if anything on the way attacks
					for m in (r as WorldRegion).mobs:
						if m.alive and m.in_combat and m.target == pl and pl.position.distance_to(m.position) < 25.0:
							foe = m
				if foe != null and pl.position.distance_to(foe.position) < 20.0:
					goal = foe.position
					if pl.position.distance_to(foe.position) > 3.0:
						goal = _bot_fine(h, slot, pl, Vector2(foe.position.x, foe.position.z), d, goal)
				elif tgt != Vector3.INF:
					# Follow a route over walkable ground (recomputed when the goal moves or we drift)
					var route: PackedVector2Array = slot[2]
					if route.is_empty() or (route[route.size() - 1] - Vector2(tgt.x, tgt.z)).length() > 8.0 or slot[3] <= 0.0:
						route = WorldLayout.path(Vector2(pl.position.x, pl.position.z), Vector2(tgt.x, tgt.z))
						slot[3] = 6.0
					slot[3] -= d
					while route.size() > 1 and (route[0] - Vector2(pl.position.x, pl.position.z)).length() < 3.0:
						route.remove_at(0)
					slot[2] = route
					foe = null
					if route.size() > 1:
						goal = Vector3(route[0].x, 0, route[0].y)
					else:
						goal = tgt
					# MB4: the coarse route ignores fences and props; walk the last ~15 m on a fine grid that does not
					var look := Vector2(goal.x, goal.z)
					for rp in route:
						look = rp
						if (rp - Vector2(pl.position.x, pl.position.z)).length() >= 15.0:
							break
					if route.size() <= 1:
						look = Vector2(tgt.x, tgt.z)
					goal = _bot_fine(h, slot, pl, look, d, goal)
			_:
				var best := 1e9
				for m in farm.mobs:
					if not m.alive:
						continue
					var dd := pl.position.distance_to(m.position)
					if dd < best:
						best = dd
						foe = m
				if foe != null:
					goal = foe.position
		if goal == Vector3.INF:
			return
		var reach := 2.5 if foe != null else 3.0
		if pl.class_id in ["arcanist", "oracle"] and foe != null:
			reach = 18.0
		for hz in h.hazards:
			var away: Vector3 = pl.position - (hz as Hazard).position
			if away.length() < (hz as Hazard).radius + 1.0:
				pl.casting = {}
				pl.move_toward_point(pl.position + away.normalized() * 4.0, d, GameData.MOVE_SPEED)
				return
		if pl.position.distance_to(goal) > reach and not pl.is_casting():
			if pl.position.distance_to(stuck["p"]) < 0.3:
				stuck["t"] += d
				if stuck["t"] > 5.0:
					stuck["t"] = 0.0
					stuck["n"] += 1
					var bl: Array = []
					for b in h._blockers_near(Vector2(pl.position.x, pl.position.z)):
						if Vector2(pl.position.x, pl.position.z).distance_to((b[0] as Vector2).lerp(b[1], 0.5)) < 8.0:
							bl.append(b)
					print("[bot] STUCK #%d at %s goal=%s quest=%s route=%s blockers=%s" % [stuck["n"], pl.position.snapped(Vector3.ONE), goal.snapped(Vector3.ONE), q.current().get("goal", ""), slot[2], bl])
					pl.position = Vector3(goal.x, pl.position.y, goal.z) + (goal - pl.position).normalized() * 0.0   # hop to the route point (the A* grid ignores fences; a player walks round them)
					slot[2] = PackedVector2Array()
			else:
				stuck["p"] = pl.position
				stuck["t"] = 0.0
			pl.move_toward_point(goal, d, GameData.MOVE_SPEED)
		elif foe != null:
			pl.target = foe
			pl.face_toward(foe)
			slot[1] -= d
			if slot[1] <= 0.0 and not pl.is_casting():
				slot[1] = 0.3
				# Damage rotation per class (slot numbers); healers patch themselves up below half health
				var rot: Array = {"oracle": [2], "arcanist": [0, 1, 0]}.get(pl.class_id, range(pl.ability_ids.size()))
				var s_i: int = rot[slot[0] % rot.size()]
				if pl.class_id == "oracle" and pl.hp_pct() < 0.5:
					pl.target = pl
					s_i = 0
				h.controller.use_slot(s_i)
				slot[0] += 1)


func _dev_flags() -> void:
	var args := _args
	if args.has("devhero"):
		# Dev (H6): --devhero=<name> [--freshhero]: a real saved hero in user://devhero.cfg (level, XP, quests persist)
		HeroProgress.path = "user://devhero.cfg"
		if args.has("freshhero"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(HeroProgress.path))
		HeroProgress.select(String(args["devhero"]))
	if args.has("level"):
		# Dev (H6c): --level=N: the hero's level in the dev worlds (no saved hero; default 20)
		HeroProgress.dev_level = int(args["level"])
	if args.has("race"):
		# Dev: --race=human|elf|orc [--sex=Female]: the hero's look in the dev worlds (--prologue etc.)
		Races.player = Races.of({"race": args["race"], "sex": args.get("sex", "Male"), "look": String(args.get("look", ""))})
		Wardrobe.no_save = true      # (a dev hero: their class's starter outfit, nothing saved)
		Wardrobe.select("", String(args.get("prologue", args.get("farm", args.get("hub", "warden")))), Races.player)
	if args.has("wear") or args.has("wearbody"):
		# Dev: --wear=<item>,<item> [--wearbody=Female]: start dressed in these pieces (not saved)
		Wardrobe.ensure_loaded()
		Wardrobe.no_save = true
		Wardrobe.body = String(args.get("wearbody", Wardrobe.body))
		for id in String(args.get("wear", "")).split(",", false):
			var i := Wardrobe.bag.find(id)
			if i >= 0:
				Wardrobe.equip(i)
	if args.has("menu"):
		# Dev: --menu=<screen>; --menu=demo shows character select with a made-up offline roster (not saved)
		if args["menu"] == "demo":
			menu.offline = true
			menu.chars = [{"name": "Aelwyn", "class": "warden"}, {"name": "Ysolde", "class": "oracle"},
				{"name": "Kaelith", "class": "arcanist"}, {"name": "Brannoc", "class": "arms"}, {"name": "Syldris", "class": "blademaster"}]
			menu.sel = int(args.get("sel", "0"))
			menu.show_screen("chars")
		else:
			menu.show_screen(args["menu"])
			if args["menu"] == "create":
				menu.name_edit.text = "Aelwyn"
				menu.name_edit.release_focus()
				menu.create_race = String(args.get("race", "human"))
				menu.create_sex = String(args.get("sex", "Male"))
				menu.create_look = Appearance.of({"look": String(args.get("look", ""))}, menu.create_race, menu.create_sex)
				if args.has("apptab"):      # Dev: --apptab opens the Appearance tab
					menu._show_tab("Appearance")
				if args.has("class"):
					menu._pick_class(String(args["class"]))
				menu._refresh_look()
	if args.has("uitest"):
		_ui_test(int(args["uitest"]), String(args.get("shots", "/tmp")))
	if args.has("uitestoff"):
		_ui_test_offline()
	if args.has("autojoin"):
		# Dev: --autojoin=<ip> --user=<name> --pass=<pw> [--register] [--hero=<class>] [--nohero]
		#   [--party=create|join] [--autoraid --minplayers=N] [--startdelay=<sec>]
		_connect_realm(args["autojoin"], int(args.get("port", str(Net.DEFAULT_PORT))))
		Net.connected.connect(func():
			if args.has("register"):
				Net.register_account(args.get("user", "Tester"), args.get("pass", "secret123"))
			else:
				Net.login(args.get("user", "Tester"), args.get("pass", "secret123")))
		Net.auth_result.connect(func(ok: bool, msg: String):
			print("[auth] ", ok, " ", msg)
			if ok and not args.has("nohero"):   # (dev: straight in as the account, no hero roster)
				var cid := String(args.get("hero", "warden"))
				Net.request("set_hero", [cid])
				_enter_online_hub(false, cid, Net.my_name))
		Net.lobby_changed.connect(func():
			if not Net.logged_in or hub == null or not args.has("party"):
				return
			if not Net.in_party():
				if has_meta("asked"):
					return
				if args["party"] == "create":
					set_meta("asked", true)
					Net.request("create_party")
				elif args["party"] == "join" and not Net.lobby["parties"].is_empty():
					set_meta("asked", true)
					Net.request("join_party", [int(Net.lobby["parties"][0][0])])
			elif Net.is_leader() and args.has("autoraid") and not args.has("startdelay") and not Net.my_party()["in_raid"]:
				var n := 0
				for sl in Net.my_party()["slots"]:
					if int(sl["peer"]) != 0:
						n += 1
				if n >= int(args.get("minplayers", "1")) and not has_meta("started"):
					set_meta("started", true)  # once: don't re-pull after the party comes back
					Net.request("start"))
		if args.has("startdelay"):
			get_tree().create_timer(float(args["startdelay"])).timeout.connect(func(): Net.request("start"))
	if args.has("autorejoin"):
		Net.rejoin_offered.connect(func(info: Dictionary):
			print("[rejoin] offered: ", info)
			Net.request("rejoin"))
	if args.has("autovote"):
		Net.vote_changed.connect(func(st: Dictionary):
			print("[vote] ", st)
			if st.get("active", false) and not Net.i_voted():
				Net.request("vote", [args["autovote"] == "yes"]))
	if args.has("autosurrender"):
		get_tree().create_timer(float(args["autosurrender"])).timeout.connect(func():
			print("[vote] calling surrender")
			_on_surrender())
	if args.has("dungeon") or args.has("dgfind") or args.has("xpbot"):
		DungeonPanel.dev_unlock = true   # (dev: the Rat Warrens gate never locks)
	if args.has("dungeon"):
		# Dev (DG1): --dungeon=<village id>[:<class>] [--dgauto]: straight into that village's dungeon with a
		#   bot-filled group (DungeonPanel's Find group); --dgauto lets a bot play the hero and lead the party through
		var dp := String(args["dungeon"]).split(":")
		var dv := "millbrook" if dp[0] == "true" else dp[0]
		var dcid := dp[1] if dp.size() > 1 else "warden"
		var dseats := DungeonPanel.fill_bots(DungeonPanel.seat([{"name": "You", "class": dcid, "bot": false, "you": true}]))
		await _enter_dungeon(dv, DungeonPanel.roster_of(dseats), args.has("dgauto"))
		if world is DungeonWorld and args.has("at") and String(args["at"]).contains(","):
			# Dev (screenshots): --at=x,z[,yaw] puts the party there; --campitch/--camyaw/--camdist set the camera
			var dwa := world as DungeonWorld
			var xz: PackedStringArray = String(args["at"]).split(",")
			for u in dwa.party_all():
				u.position = dwa.clamp_to_arena(Vector3(float(xz[0]) + randf_range(-1.5, 1.5), 0, float(xz[1]) + randf_range(0.5, 2.5)))
				dwa.force_position(u)
			if xz.size() > 2:
				dwa.player.rotation.y = float(xz[2])
				controller.yaw = float(xz[2])
		if controller != null and world is DungeonWorld:
			controller.pitch = float(args.get("campitch", str(controller.pitch)))
			controller.yaw = float(args.get("camyaw", str(controller.yaw)))
			controller.dist = float(args.get("camdist", str(controller.dist)))
		if args.has("dgwipe") and world is DungeonWorld:   # (dev: --dgwipe=<sec> kills the whole party then: the wipe reset)
			var dw0 := world as DungeonWorld
			get_tree().create_timer(float(args["dgwipe"])).timeout.connect(func():
				if is_instance_valid(dw0):
					print("[dungeon] dev: wiping the party")
					for u in dw0.party_alive():
						u.die())
	if args.has("hub"):
		await _enter_hub(args["hub"], false)
		if args.has("farmbot"):   # (Dev: --hub=<class> --farmbot [--quest=<id>] plays the island's quests)
			_farm_dev()
		_hub_dev()
	if args.has("prologue"):
		# Dev: --prologue=<class> [--at=<village id>|lookout<N>|bridge|ford|huts] [--prologuebot [--pshots=<dir>] [--quit]]:
		#   start as a new hero on the prologue's island; the bot walks Millbrook → … → the causeway on the roads,
		#   printing each leg's time, stuck spots and fps (and screenshots along the way)
		await _enter_hub(args["prologue"], false, true)
		_prologue_dev()
		_hub_dev()
	if args.has("farm"):
		# Dev: --farm=<class> [--farmbot] [--farmstage=leader|saved]: play the starting farm (--farmbot fights it alone)
		#   [--story=N]: skip the farm and start the story at step N (--farmbot plays it)
		await _enter_hub(args["farm"], false, not args.has("story"))
		if args.has("story"):
			hub.player.position = hub.farm.position + FarmRegion.FARM_SPAWN
		_farm_dev()
		_hub_dev()
	if args.has("perfoff") and hub != null:
		# Dev: --perfoff=fx,shadow,terrain,glow switches parts off to see what costs frame time
		var off: PackedStringArray = String(args["perfoff"]).split(",")
		get_tree().create_timer(0.5).timeout.connect(func():
			if "folk" in off and hub.prologue != null:
				hub.prologue.folk_off = true   # (no townsfolk Units: they are freed and never spawn)
			if "worksites" in off:
				for n in get_tree().root.find_children("WorkSites", "Node3D", true, false):
					(n as Node3D).visible = false
			if "fx" in off:
				for e in get_tree().root.find_children("*", "GPUParticles3D", true, false):
					e.visible = false
			if "shadow" in off and hub._sun != null:
				hub._sun.shadow_enabled = false
			if "terrain" in off and hub.terrain != null:
				hub.terrain.visible = false
			if "grass" in off and hub.cover != null:
				hub.cover.visible = false
			if "wild" in off and hub.prologue != null and hub.prologue._wild_node != null:
				hub.prologue._wild_node.visible = false   # (the wild props and the roadside pieces)
			if hub.atmos != null:
				hub.atmos.visible = not "atmos" in off
				hub.atmos.rays_on = not "rays" in off
			if "glow" in off and hub._env != null:
				hub._env.glow_enabled = false
			if hub._env != null:
				hub._env.volumetric_fog_enabled = hub._env.volumetric_fog_enabled and not "fog" in off
				hub._env.ssao_enabled = hub._env.ssao_enabled and not "ssao" in off
				hub._env.ssil_enabled = hub._env.ssil_enabled and not "ssil" in off
			if "msaa" in off:
				get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			if "trees" in off:
				for m in get_tree().root.find_children("*", "MultiMeshInstance3D", true, false):
					m.visible = false
			if "dump" in off:
				var counts := {}
				for g in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
					if not (g as GeometryInstance3D).is_visible_in_tree():
						continue
					var gi := g as GeometryInstance3D
					var cam := get_viewport().get_camera_3d().global_position
					var dist := gi.global_transform * gi.get_aabb().get_center()
					var d := cam.distance_to(dist)
					if d < gi.visibility_range_begin or (gi.visibility_range_end > 0.0 and d > gi.visibility_range_end):
						continue
					var mesh: Mesh = (g as MeshInstance3D).mesh if g is MeshInstance3D else \
						((g as MultiMeshInstance3D).multimesh.mesh if g is MultiMeshInstance3D else null)
					var mn := "" if mesh == null else (mesh.resource_name if mesh.resource_name != "" else mesh.get_class())
					var owner_n: Node = g.get_parent()
					while owner_n != null and owner_n.get_script() == null:
						owner_n = owner_n.get_parent()
					var on := "?" if owner_n == null else String(owner_n.get_script().resource_path.get_file())
					var key := "%s %s %s" % [g.get_class(), mn, on]
					counts[key] = int(counts.get(key, 0)) + 1
				var ks := counts.keys()
				ks.sort_custom(func(a, b): return counts[a] > counts[b])
				for k in ks.slice(0, 25):
					print("[dump] %5d %s" % [counts[k], k])
			if "lights" in off:
				for l in get_tree().root.find_children("*", "OmniLight3D", true, false):
					l.visible = false)
	if args.has("autostart"):
		_start_solo(args["autostart"], args.has("autoplay"))
	if args.has("zoom") and controller:
		controller.dist = float(args["zoom"])
		controller.pitch = 0.3
	if args.has("fxtest") and world:
		# Dev: fire skill visuals on a loop for screenshots
		var aid: String = args["fxtest"]
		var t := Timer.new()
		t.wait_time = 0.9
		t.autostart = true
		add_child(t)
		t.timeout.connect(func():
			if world and world.player:
				var pl: Unit = world.player
				pl.cooldowns.clear()
				pl.gcd_remaining = 0.0
				pl.resource = pl.max_resource
				pl.combo = 5
				pl.target = world.boss
				pl.face_toward(world.boss)
				var pt := world.boss.flat_pos() + (pl.flat_pos() - world.boss.flat_pos()).normalized() * 6.0
				var err := pl.use_ability(aid, world.boss, pt)
				if err != "":
					SkillFx.ability(world, pl, aid, world.boss, pt))
	if args.has("animfreeze"):
		DragonRig.debug_freeze = float(args["animfreeze"])
	if args.has("bossfx") and world:
		# Dev: --bossfx=roar|breath|meteor|pools|tail|pulse|cataclysm|claw|bite|claw_l|claw_r|stomp|melee|takeoff [--bossfx-every=5]
		var t2 := Timer.new()
		t2.wait_time = float(args.get("bossfx-every", "5"))
		t2.autostart = true
		add_child(t2)
		var fire := func():
			if world == null:
				return
			var br: DragonBrain = world.boss.brain
			var who: Unit = world.player if world.player != null else world.party_all()[0]
			match String(args["bossfx"]):
				"roar":
					world.boss_fx("wake")
				"breath":
					br._flame_breath()
				"meteor":
					for i in 2:
						world.add_hazard(Hazard.circle(who.position + Vector3(i * 9.0 - 4.5, 0, -3), 6.0, 3.0, 0.0, "Meteor", world.boss))
				"pools":
					br._cinder_pools()
				"tail":
					br._tail_lash()
				"pulse":
					world.boss_fx("pulse")
				"cataclysm":
					br._cataclysm()
				"claw":
					world.boss_fx("claw", who)
				"bite", "claw_l", "claw_r", "stomp":
					world.boss.model.play(String(args["bossfx"]), who)
				"melee":
					SkillFx.auto_attack(world, world.boss, who)
				"takeoff":
					world.boss_fx("takeoff")
		t2.timeout.connect(fire)
		get_tree().create_timer(0.5).timeout.connect(fire)
	if args.has("nomenu"):
		menu.hide_all()
		if args.has("autostart"):
			hud.visible = false
	if args.has("cam"):
		var c: PackedStringArray = String(args["cam"]).split(",")
		var cam := Camera3D.new()
		cam.fov = 60
		add_child(cam)
		cam.position = Vector3(float(c[0]), float(c[1]), float(c[2]))
		var look := Vector3(float(c[3]), float(c[4]), float(c[5])) if c.size() >= 6 else Vector3(0, 4, 0)
		cam.look_at(look)
		cam.make_current()
	if args.has("orbit") and hub and hub.prologue != null:
		# Dev: --orbit=<village id|x;z>[,radius,height,deg_per_sec,start_deg,look_up]: a camera circling a
		# village square (speed 0: a still), for screenshots and README clips. Add --clean to hide the UI.
		var o: PackedStringArray = String(args["orbit"]).split(",")
		var c2 := Vector2.ZERO
		for v in PrologueData.layout["villages"]:
			if String(v["id"]) == o[0]:
				c2 = v["centre"]
		if o[0].contains(";"):
			c2 = Vector2(float(o[0].get_slice(";", 0)), float(o[0].get_slice(";", 1)))
		_orbit = {"c": c2, "r": float(o[1]) if o.size() > 1 else 55.0, "h": float(o[2]) if o.size() > 2 else 28.0,
			"speed": deg_to_rad(float(o[3]) if o.size() > 3 else 5.0), "a": deg_to_rad(float(o[4]) if o.size() > 4 else 30.0),
			"up": float(o[5]) if o.size() > 5 else 3.0}
		_orbit_cam = Camera3D.new()
		_orbit_cam.fov = 50
		add_child(_orbit_cam)
		_orbit_cam.make_current()
		hub.terrain.terrain.set_camera(_orbit_cam)
	if args.has("herocam") and hub:
		var hc: PackedStringArray = String(args["herocam"]).split(",")
		_hero_cam_off = Vector3(float(hc[0]), float(hc[1]), float(hc[2]))
		_hero_cam = Camera3D.new()
		_hero_cam.fov = 45
		add_child(_hero_cam)
		_hero_cam.make_current()
		if hub != null and hub.terrain != null and hub.terrain.terrain != null:
			hub.terrain.terrain.set_camera(_hero_cam)
	if args.has("inventory") and hub != null and hub.inventory_ui != null:
		hub.inventory_ui.set_open(true)   # dev: --inventory opens the character window (screenshots)
	if args.has("escmenu") and hud:
		hud.set_menu_open(true)  # dev: screenshot the game menu
	if args.has("rejoinpreview"):
		menu.show_rejoin({"slot": 0, "class": "arcanist", "boss_pct": 0.63, "time": 134.0, "alive": 4, "party": 5,
			"hero_alive": true, "finished": false, "started": true})
	if args.has("speed"):
		Engine.time_scale = float(args["speed"])
	if args.has("screenshot"):
		_shot_path = args["screenshot"]
		_shot_at = float(args.get("shot-at", "3"))
		if hub != null:   # (set after the world loaded: shot-at counts from then, at least shot-after-load)
			_shot_at = _clock + maxf(_shot_at, float(args.get("shot-after-load", "3")))


# ------------------------------------------------------------------ arena

func _build_arena() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	# Dark, ash-choked sky: black overhead, a smouldering red band at the horizon.
	sky_mat.sky_top_color = Color(0.035, 0.012, 0.018)
	sky_mat.sky_horizon_color = Color(0.46, 0.12, 0.045)
	sky_mat.ground_horizon_color = Color(0.38, 0.1, 0.035)
	sky_mat.ground_bottom_color = Color(0.08, 0.015, 0.008)
	sky_mat.sky_curve = 0.1
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.38, 0.35)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.95
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 0.8
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.fog_enabled = true
	env.fog_light_color = Color(0.3, 0.09, 0.045)
	env.fog_density = 0.0075
	env.fog_sky_affect = 0.75
	env.fog_height = 1.0
	env.fog_height_density = 0.05   # low smoke hugging the ground
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	env.adjustment_contrast = 1.12
	Gfx.setup(_args)
	Gfx.attach(get_window())
	Gfx.apply(env)
	if Gfx.high:
		env.volumetric_fog_albedo = Color(0.55, 0.22, 0.12)   # ash smoke, lit red by the lava
		env.volumetric_fog_density = 0.0025
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50), deg_to_rad(35), 0)
	sun.light_color = Color(1.0, 0.62, 0.48)   # dim, filtered through ash
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)
	var first := get_child_count()   # (the arena's scenery from here on: gathered into arena_scenery below)

	# Warm under-light from the lava
	for i in 4:
		var a := TAU * i / 4.0 + 0.4
		var l := OmniLight3D.new()
		l.position = Vector3(cos(a) * 30.0, 1.0, sin(a) * 30.0)
		l.light_color = Color(1.0, 0.34, 0.08)
		l.omni_range = 24.0
		l.light_energy = 2.2
		add_child(l)

	# Cracked stone platform with glowing seams
	var stone_noise := FastNoiseLite.new()
	stone_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	stone_noise.frequency = 0.035
	stone_noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_DIV
	var stone_tex := NoiseTexture2D.new()
	stone_tex.noise = stone_noise
	stone_tex.seamless = true
	stone_tex.width = 512
	stone_tex.height = 512
	var stone_ramp := Gradient.new()
	stone_ramp.offsets = PackedFloat32Array([0.0, 0.55, 0.85, 1.0])
	stone_ramp.colors = PackedColorArray([Color(0.33, 0.29, 0.27), Color(0.27, 0.23, 0.22),
		Color(0.16, 0.13, 0.13), Color(0.05, 0.03, 0.03)])
	stone_tex.color_ramp = stone_ramp
	var normal_tex := NoiseTexture2D.new()
	normal_tex.noise = stone_noise
	normal_tex.seamless = true
	normal_tex.as_normal_map = true
	normal_tex.bump_strength = 6.0
	normal_tex.width = 512
	normal_tex.height = 512
	var crack_tex := NoiseTexture2D.new()
	crack_tex.noise = stone_noise
	crack_tex.seamless = true
	crack_tex.width = 512
	crack_tex.height = 512
	var crack_ramp := Gradient.new()
	crack_ramp.offsets = PackedFloat32Array([0.0, 0.9, 0.97, 1.0])
	crack_ramp.colors = PackedColorArray([Color(0, 0, 0), Color(0, 0, 0), Color(1.0, 0.35, 0.05), Color(1.0, 0.6, 0.2)])
	crack_tex.color_ramp = crack_ramp
	var floor_m := StandardMaterial3D.new()
	floor_m.albedo_texture = stone_tex
	floor_m.normal_enabled = true
	floor_m.normal_texture = normal_tex
	floor_m.emission_enabled = true
	floor_m.emission_texture = crack_tex
	floor_m.emission_energy_multiplier = 1.4
	floor_m.roughness = 0.9
	floor_m.uv1_scale = Vector3(0.07, 0.07, 0.07)
	floor_m.uv1_triplanar = true
	floor_m.uv1_world_triplanar = true
	var floor_mesh := Models.cyl(32.0, 34.5, 2.0)
	floor_mesh.radial_segments = 72
	Models.part(self, floor_mesh, floor_m, Vector3(0, -1.0, 0))
	# Rim stones
	var rim_m := Models.mat(Color(0.2, 0.17, 0.16), 0.0, 0.95)
	for i in 36:
		var a := TAU * i / 36.0
		Models.part(self, Models.box(5.2, 0.5, 1.4), rim_m, Vector3(cos(a) * 32.3, 0.05, sin(a) * 32.3),
			Vector3(0, -a + PI / 2.0, 0))

	# Lava sea (animated shader)
	var lava_mat := ShaderMaterial.new()
	lava_mat.shader = load("res://shaders/lava.gdshader")
	for k in 2:
		var n := FastNoiseLite.new()
		n.frequency = 0.012 if k == 0 else 0.02
		n.fractal_octaves = 4
		n.seed = 7 + k * 31
		var t := NoiseTexture2D.new()
		t.noise = n
		t.seamless = true
		t.width = 256
		t.height = 256
		t.generate_mipmaps = true
		lava_mat.set_shader_parameter("noise_a" if k == 0 else "noise_b", t)
	var lava := PlaneMesh.new()
	lava.size = Vector2(400, 400)
	var lava_mi := MeshInstance3D.new()
	lava_mi.mesh = lava
	lava_mi.material_override = lava_mat
	lava_mi.position = Vector3(0, -1.6, 0)
	lava_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lava_mi)

	# Pillars with burning braziers
	var pillar_m := Models.mat(Color(0.17, 0.14, 0.14), 0.0, 0.9)
	var gold := Models.mat(Color(0.6, 0.45, 0.2), 0.0, 0.5)
	for i in 10:
		var a := TAU * i / 10.0
		var p := Vector3(cos(a), 0, sin(a)) * 34.0
		var broken := i % 3 == 1
		var h := 6.0 if broken else 10.0
		Models.part(self, Models.cyl(1.0, 1.4, h), pillar_m, p + Vector3(0, h / 2.0 - 0.5, 0))
		Models.part(self, Models.box(3.0, 0.6, 3.0), pillar_m, p + Vector3(0, 0, 0))
		if broken:
			Models.part(self, Models.cyl(1.0, 1.0, 3.0), pillar_m, p + Vector3(2.5, 0.3, 1.0), Vector3(0.2, a, PI / 2))
			continue
		Models.part(self, Models.cyl(1.1, 0.6, 0.8), gold, p + Vector3(0, h, 0))
		var fire := Vfx.emitter({"amount": 40, "lifetime": 0.9, "one_shot": false, "vmin": 1.5, "vmax": 3.0,
			"direction": Vector3.UP, "spread": 12.0, "sphere": 0.45, "size": 1.1, "grow": true,
			"colors": [Color(1, 0.9, 0.5, 1), Color(1, 0.45, 0.1, 0.9), Color(0.5, 0.1, 0.02, 0.4), Color(0.1, 0.05, 0.05, 0)]})
		fire.position = p + Vector3(0, h + 0.5, 0)
		add_child(fire)
		var fl := OmniLight3D.new()
		fl.position = p + Vector3(0, h + 1.5, 0)
		fl.light_color = Color(1, 0.55, 0.2)
		fl.omni_range = 14.0
		fl.light_energy = 1.2
		add_child(fl)

	# Rocks scattered at the edge and distant volcanoes
	var rock_m := Models.mat(Color(0.12, 0.1, 0.1), 0.0, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in 26:
		var a := rng.randf() * TAU
		var d := rng.randf_range(36.0, 60.0)
		var rs := rng.randf_range(1.0, 4.0)
		var rock := SphereMesh.new()
		rock.radial_segments = 6
		rock.rings = 4
		rock.radius = rs
		rock.height = rs * 1.4
		Models.part(self, rock, rock_m, Vector3(cos(a) * d, -1.2, sin(a) * d),
			Vector3(rng.randf(), rng.randf() * TAU, rng.randf()), Vector3(1.0, rng.randf_range(0.6, 1.6), 1.2))
	for i in 6:
		var a := TAU * i / 6.0 + 0.3
		var d := rng.randf_range(140.0, 190.0)
		var hgt := rng.randf_range(45.0, 85.0)
		var cone := Models.cyl(hgt * 0.08, hgt * 0.75, hgt)
		cone.radial_segments = 12
		var vp := Vector3(cos(a) * d, hgt / 2.0 - 4.0, sin(a) * d)
		Models.part(self, cone, Models.mat(Color(0.09, 0.05, 0.05), 0.0, 1.0), vp)
		Models.part(self, Models.cyl(hgt * 0.07, hgt * 0.08, 0.5), Models.mat(Color(1.0, 0.4, 0.1), 4.0),
			vp + Vector3(0, hgt / 2.0, 0))

	Vfx.embers_ambient(self, 40.0)
	# The scenery in one node, so it can be hidden while heroes are in the open world: the prologue island
	# is 3 km long and covers the arena's spot (its volcanoes would stand among the villages)
	arena_scenery = Node3D.new()
	arena_scenery.name = "ArenaScenery"
	var parts: Array = get_children().slice(first)
	add_child(arena_scenery)
	for n in parts:
		n.reparent(arena_scenery, true)

	menu_camera = Camera3D.new()
	menu_camera.position = Vector3(20, 11, 30)
	menu_camera.fov = 60
	add_child(menu_camera)
	menu_camera.look_at(Vector3(0, 4, 0))
	menu_camera.make_current()
	preview = Models.make_dragon()
	preview.name = "PreviewDragon"
	preview.rotation.y = PI * 0.85
	add_child(preview)


## Dev: --uitest=<port> [--shots=<dir>]: the online front end against a local realm (a server started with
## --server --port=<port>): register, the hero roster, create a hero (and a duplicate name), Enter World,
## the game menu, Character Select. Prints [uitest] lines and saves screenshots.
func _ui_test(port: int, dir: String) -> void:
	var user := "Uitest%d" % (randi() % 100000)
	var shot := func(nm: String):
		await get_tree().create_timer(1.2).timeout
		get_viewport().get_texture().get_image().save_png(dir.path_join("uitest_%s.png" % nm))
		print("[uitest] screenshot ", nm)
	Net.chars_received.connect(func(list: Array, err: String): print("[uitest] roster %s err '%s'" % [str(list.map(func(c): return c["name"])), err]))
	_connect_realm("127.0.0.1", port)
	await Net.connected
	Net.register_account(user, "secret123")
	var ok: bool = (await Net.auth_result)[0]
	print("[uitest] registered %s: %s" % [user, ok])
	await Net.chars_received
	await shot.call("create")
	Net.request("create_char", ["Testhero%s" % char(97 + randi() % 26), "oracle"])
	await Net.chars_received
	Net.request("create_char", [menu.chars[0]["name"], "warden"])   # (taken: must be refused)
	await Net.chars_received
	await shot.call("chars")
	menu.sel = 0
	await _play_hero(menu.chars[0], false)
	await get_tree().create_timer(2.0).timeout
	print("[uitest] in the world as %s (%s); roster name %s" % [hub.player.unit_name, hub.player.class_id, Net.peer_name(Net.my_id())])
	menu.show_screen("game_menu")
	await shot.call("game_menu")
	menu.hide_all()
	# Position: walk somewhere, leave for character select, come back
	var spot := hub.player.position + Vector3(9.0, 0, 6.0)
	_place_saved([spot.x, spot.y, spot.z, 1.2])
	await get_tree().create_timer(1.5).timeout
	print("[uitest] moved to %s" % str(hub.player.position))
	_to_char_select()
	await Net.chars_received
	print("[uitest] the realm kept %s" % str(menu.chars[0].get("pos", "nothing")))
	await shot.call("back_to_chars")
	await _play_hero(menu.chars[0], false)
	print("[uitest] back in the world at %s (facing %.2f)" % [str(hub.player.position), hub.player.rotation.y])
	# Raid: join from another spot, end the raid, come back to that spot
	var before := hub.player.position + Vector3(-12.0, 0, 4.0)
	_place_saved([before.x, before.y, before.z, 2.5])
	await get_tree().create_timer(1.5).timeout
	print("[uitest] joining a raid from %s" % str(hub.player.position))
	Net.request("create_party")
	await get_tree().create_timer(1.0).timeout
	Net.request("start")
	while world == null:
		await get_tree().process_frame
	print("[uitest] in the raid")
	await get_tree().create_timer(3.0).timeout
	Net.request("to_lobby")
	while hub == null or not hub.loaded:
		await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	print("[uitest] after the raid at %s (facing %.2f)" % [str(hub.player.position), hub.player.rotation.y])
	get_tree().quit()


## Dev: --uitestoff: the same position round trip offline (writes client.cfg: back it up first).
func _ui_test_offline() -> void:
	menu.remember("offline_chars", [{"name": "Offtest", "class": "warden"}])
	menu._go_offline()
	await _play_hero(menu.chars[0], false)
	var spot := hub.player.position + Vector3(-7.0, 0, 11.0)
	_place_saved([spot.x, spot.y, spot.z, -0.8])
	print("[uitest] offline: moved to %s" % str(hub.player.position))
	_to_char_select()
	print("[uitest] offline: kept %s" % str(menu.chars[0].get("pos", "nothing")))
	await _play_hero(menu.chars[0], false)
	print("[uitest] offline: back at %s (facing %.2f)" % [str(hub.player.position), hub.player.rotation.y])
	get_tree().quit()


# ------------------------------------------------------------------ headless sim

func _parse_args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		var s := String(a).trim_prefix("--")
		var kv := s.split("=", true, 1)
		out[kv[0]] = kv[1] if kv.size() > 1 else "true"
	return out


func _run_sim(args: Dictionary) -> void:
	var cid: String = args.get("class", "warden")
	var runs := int(args.get("runs", "3"))
	var wins := 0
	for r in runs:
		seed(1000 + r)
		var w := RaidWorld.new()
		w.visuals = false
		w.instant_spells = true
		add_child(w)
		if args.has("comp"):
			# e.g. --comp=arcanist,arcanist,blademaster,oracle,arcanist  (first slot is "You", all bots)
			var roster: Array = []
			var idx := {}
			var list: PackedStringArray = String(args["comp"]).split(",")
			for i in list.size():
				roster.append({"class": list[i], "peer": 1 if i == 0 else 0,
					"name": "You" if i == 0 else RaidWorld.bot_name(list[i], idx)})
			w.setup_roster(roster, 1, true)
		else:
			w.setup(cid, true)
		var steps := 0
		var min_res := {}
		while not w.finished and steps < 20 * 700:
			w.tick(0.05)
			steps += 1
			for u in w.party_all():
				if u.resource_type == "mana" and u.alive:
					min_res[u] = minf(float(min_res.get(u, 1.0)), u.resource_pct())
		if w.victory:
			wins += 1
		print("=== Run %d (%s): %s at %s, boss %.1f%% ===" % [r + 1, cid,
			"VICTORY" if w.victory else ("DEFEAT" if w.finished else "TIMEOUT"),
			RaidWorld.fmt_time(w.fight_time), w.boss.hp_pct() * 100.0])
		var t := maxf(w.fight_time, 1.0)
		for u in w.party_all():
			print("  %-8s %-11s dmg %7d (%4d dps)  heal %7d (%4d hps)  %s" % [u.unit_name, u.class_id,
				int(w.damage_done.get(u, 0.0)), int(float(w.damage_done.get(u, 0.0)) / t),
				int(w.healing_done.get(u, 0.0)), int(float(w.healing_done.get(u, 0.0)) / t),
				"alive" if u.alive else "DEAD"])
			if args.has("verbose"):
				var taken: Dictionary = w.damage_taken.get(u, {})
				var parts: Array = []
				for k in taken:
					parts.append("%s=%d" % [k, int(taken[k])])
				print("      moved %.0fs | min mana %d%% | taken: %s" % [float(w.move_time.get(u, 0.0)),
					int(float(min_res.get(u, 1.0)) * 100), ", ".join(parts)])
		for d in w.death_log:
			print("  death: ", d)
		for p in w.phase_log:
			print("  ", p)
		w.free()
	print("WINS %d / %d" % [wins, runs])
	get_tree().quit()
