class_name DungeonPanel
extends CanvasLayer
## The dungeon window (walk into a dungeon's cave mouth, HubWorld._tick_dungeon_gates): the dungeon's name,
## level, boss and story line, the 5-seat group (1 tank, 1 healer, 3 damage) with the hero in their class's
## role, and three actions:
##   Find group     the Dungeon Finder. Offline (and online until the realm queue, DG10) it fills every empty
##                  seat with a bot of the missing role after a short search. Online in a party, the party's
##                  heroes take their seats first.
##   Create party   online: the War Party window (create or join a party with other heroes). Offline: disabled.
##   Enter dungeon  once all 5 seats are filled: offline, the hub emits dungeon_requested and main builds the
##                  DungeonWorld; online it waits for the realm's finder (DG10).
## Not modal: the hero can still move; walking away closes it. Esc / × close it. docs/DUNGEONS.md.

const ROLES := ["tank", "healer", "damage", "damage", "damage"]
const ROLE_COL := {"tank": Color(0.5, 0.7, 1.0), "healer": Color(0.5, 0.95, 0.55), "damage": Color(1.0, 0.55, 0.42)}
const ROLE_NAME := {"tank": "Tank", "healer": "Healer", "damage": "Damage"}
const BOT_CLASS := {"tank": "warden", "healer": "oracle"}
const DPS := ["blademaster", "arcanist", "arms"]

var hub: Node                 # HubWorld
var root: Control
var d: Dictionary = {}        # the WorldData.DUNGEONS entry shown
var seats: Array = []         # 5 x {"name", "class", "bot", "you"} ({} = empty)
var _title: Label
var _sub: Label
var _blurb: Label
var _boss: Label
var _rows: VBoxContainer
var _status: Label
var _find: Button
var _party: Button
var _enter: Button
var _searching := false
static var dev_unlock := false   # dev flags (--dgenter, --xpbot ...): the gate never locks


func setup(world: Node) -> void:
	hub = world
	layer = 6
	_build()
	root.visible = false


const LOCKED_MSG := "Hal has not sent you here yet. Finish his errand in the mill first."


## The gate is locked for this hero (the story has not sent them here yet).
func locked() -> bool:
	return not dev_unlock and hub != null and hub.quests != null and not hub.quests.dungeon_open(d)


func is_open() -> bool:
	return root.visible


func open(dg: Dictionary) -> void:
	d = dg
	_searching = false
	_title.text = String(d.get("name", "Dungeon"))
	_sub.text = "Dungeon  ·  Level %d  ·  5 heroes" % int(d.get("level", 1))
	_blurb.text = String(d.get("blurb", ""))
	_boss.text = "Final boss:  %s" % String(d.get("boss", "?"))
	_seat_party()
	_status.text = "Find a group, or form a party with other heroes."
	if locked():
		_status.text = LOCKED_MSG
	root.visible = true
	_refresh()


func close() -> void:
	root.visible = false
	_searching = false
	d = {}


func _unhandled_input(ev: InputEvent) -> void:
	if root.visible and ev is InputEventKey and ev.pressed and not ev.echo and (ev as InputEventKey).physical_keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


## The hero's role from their class: Warden tanks, Oracle heals, every other class deals damage.
static func role_of(cid: String) -> String:
	var r := String(GameData.CLASSES.get(cid, {}).get("role", "melee"))
	return r if r in ["tank", "healer"] else "damage"


## Fills `seats` (5, by ROLES) with the given heroes (each {"name", "class", "bot", "you"}), each in the first
## free seat of their role; heroes whose role is full are left out (returned).
static func seat(heroes: Array) -> Array:
	var out: Array = []
	for i in ROLES.size():
		out.append({})
	for h in heroes:
		var r := role_of(String(h["class"]))
		var placed := false
		for i in ROLES.size():
			if ROLES[i] == r and (out[i] as Dictionary).is_empty():
				out[i] = h
				placed = true
				break
		if not placed:
			push_warning("dungeon: no %s seat left for %s" % [r, h["name"]])
	return out


## Bots for every empty seat, by its role (the bot names the raid uses).
static func fill_bots(cur: Array) -> Array:
	var out: Array = cur.duplicate(true)
	var name_idx := {}
	var k := 0
	for i in ROLES.size():
		if not (out[i] as Dictionary).is_empty():
			continue
		var r: String = ROLES[i]
		var cid: String = BOT_CLASS.get(r, DPS[k % DPS.size()])
		if r == "damage":
			k += 1
		out[i] = {"name": RaidWorld.bot_name(cid, name_idx), "class": cid, "bot": true, "you": false}
	return out


## The seats as a RaidWorld/DungeonWorld roster: [{"class", "peer" (1 = this hero, 0 = a bot), "name"}].
static func roster_of(s: Array) -> Array:
	var out: Array = []
	for e in s:
		if (e as Dictionary).is_empty():
			continue
		out.append({"class": String(e["class"]), "peer": 1 if e["you"] else 0, "name": String(e["name"])})
	return out


func _seat_party() -> void:
	var heroes: Array = [{"name": String(hub.player.unit_name), "class": String(hub.player.class_id), "bot": false, "you": true}]
	if hub.online and Net.in_party():
		for s in Net.my_party().get("slots", []):
			var peer := int(s.get("peer", 0))
			if peer != 0 and peer != Net.my_id() and String(s.get("class", "")) != "":
				heroes.append({"name": String(s.get("name", "Party member")), "class": String(s["class"]), "bot": false, "you": false})
	seats = seat(heroes)


func _full() -> bool:
	return seats.all(func(s): return not (s as Dictionary).is_empty())


func _on_find() -> void:
	if locked():
		_refresh()
		return
	if _searching or _full():
		return
	_searching = true
	_status.text = "Searching the realm for heroes…" if hub.online else "Gathering adventurers…"
	_refresh()
	await get_tree().create_timer(1.4).timeout
	if not _searching or not root.visible:
		return
	_searching = false
	seats = fill_bots(seats)
	_status.text = "Group ready! The empty seats were filled with bots."
	_refresh()


func _on_party() -> void:
	close()
	hub.party_requested.emit()


func _on_enter() -> void:
	if locked():
		_refresh()
		return
	if hub.online or not _full():
		_status.text = "Online dungeons open with the realm's finder. Play offline to go in now."
		_status.add_theme_color_override("font_color", Color(1.0, 0.75, 0.4))
		return
	var v := ""
	for k in WorldData.DUNGEONS:
		if String(WorldData.DUNGEONS[k]["id"]) == String(d.get("id", "")):
			v = String(k)
	var r := roster_of(seats)
	close()
	hub.dungeon_requested.emit(v, r)


func _refresh() -> void:
	for c in _rows.get_children():
		c.queue_free()
	var free := {"tank": 0, "healer": 0, "damage": 0}
	for i in ROLES.size():
		var s: Dictionary = seats[i]
		var r: String = ROLES[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var tag := UITheme.title(ROLE_NAME[r].to_upper(), 13, ROLE_COL[r])
		tag.custom_minimum_size = Vector2(72, 0)
		row.add_child(tag)
		var who := Label.new()
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if s.is_empty():
			free[r] += 1
			who.text = "· searching ·" if _searching else "— empty —"
			who.add_theme_color_override("font_color", Color(0.55, 0.52, 0.48))
		else:
			var cname := String(GameData.CLASSES.get(String(s["class"]), {}).get("name", s["class"]))
			who.text = "%s  (%s)%s" % [s["name"], cname, "" if s["you"] else ("  · bot" if s["bot"] else "")]
			if s["you"]:
				who.add_theme_color_override("font_color", UITheme.GOLD)
		row.add_child(who)
		_rows.add_child(row)
	_status.remove_theme_color_override("font_color")
	if locked():
		_find.disabled = true
		_enter.disabled = true
		_status.text = LOCKED_MSG
		_status.add_theme_color_override("font_color", Color(1.0, 0.75, 0.4))
		return
	var full := _full()
	_find.disabled = full or _searching
	_find.text = "Searching…" if _searching else "Find group"
	_party.disabled = not hub.online
	_party.tooltip_text = "Form or join a party with other heroes" if hub.online else "Log in to the realm to party with other heroes"
	_enter.disabled = not full
	if not full and not _searching:
		var need: Array = []
		for r in ["tank", "healer", "damage"]:
			if free[r] > 0:
				need.append("%d %s" % [free[r], ROLE_NAME[r].to_lower()])
		_status.text = "Needs " + ", ".join(need) + ". Bots fill any empty seat."


func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.theme()
	add_child(root)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.iron_panel_hud())
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -230
	panel.offset_right = 230
	panel.offset_top = -40
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	root.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	vb.custom_minimum_size = Vector2(440, 0)
	panel.add_child(vb)
	var head := HBoxContainer.new()
	_title = UITheme.title("Dungeon", 26)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	var x := Button.new()
	x.text = "×"
	x.flat = true
	x.tooltip_text = "Close (Esc)"
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(28, 28)
	x.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	x.add_theme_font_size_override("font_size", 34)
	x.add_theme_color_override("font_color", Color(0.85, 0.72, 0.45))
	x.add_theme_color_override("font_hover_color", Color(1.0, 0.85, 0.5))
	x.pressed.connect(close)
	head.add_child(x)
	vb.add_child(head)
	_sub = UITheme.title("", 14, UITheme.GOLD_DIM)
	vb.add_child(_sub)
	vb.add_child(UITheme.divider())
	_blurb = Label.new()
	_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_blurb.add_theme_font_size_override("font_size", 15)
	vb.add_child(_blurb)
	_boss = UITheme.title("", 16, Color(0.75, 0.95, 0.45))
	vb.add_child(_boss)
	vb.add_child(UITheme.divider())
	vb.add_child(UITheme.title("Group", 16, UITheme.GOLD_DIM))
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 3)
	vb.add_child(_rows)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 14)
	vb.add_child(_status)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	_find = Button.new()
	_find.text = "Find group"
	_find.tooltip_text = "Dungeon Finder: fill the group by role (bots take any seat nobody fills)"
	_find.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_find.pressed.connect(_on_find)
	bar.add_child(_find)
	_party = Button.new()
	_party.text = "Create party"
	_party.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_party.pressed.connect(_on_party)
	bar.add_child(_party)
	vb.add_child(bar)
	_enter = Button.new()
	_enter.text = "Enter dungeon"
	_enter.custom_minimum_size = Vector2(0, 38)
	_enter.pressed.connect(_on_enter)
	vb.add_child(_enter)
	var hint := UITheme.title("1 tank · 1 healer · 3 damage   ·   Esc closes", 12, UITheme.GOLD_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(hint)
