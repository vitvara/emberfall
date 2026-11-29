class_name QuestLog
extends Node
## The story after the farm (WorldData.STORY), one step at a time:
##   talk  - walk up to an NPC (a "!" floats over them) and press F; their dialog pages play
##   kill  - defeat the listed beasts (PlaceRegion.beast_slain)
##   reach - walk into a place
## Shows a tracker, a "[F] Talk" prompt and the dialog. Progress is reported (progressed) so main can
## save it; dev runs pass the step to start at.

signal progressed(step: int)

var hub: HubWorld
var step := -1              # index into WorldData.STORY (-1: the farm's quest is still running)
var _killed := {}
var _pages: Array = []
var _page := 0
var _dialog_open := false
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


func setup(world: HubWorld) -> QuestLog:
	hub = world
	_build_ui()
	for r in hub.regions:
		if r is PlaceRegion:
			(r as PlaceRegion).beast_slain.connect(_on_beast_slain)
	return self


## Begin (or resume) the story at a step.
func start(at_step: int) -> void:
	step = at_step
	_killed.clear()
	_refresh()
	if current() != {}:
		_show_banner("New quest: " + String(current()["title"]))


func current() -> Dictionary:
	if step < 0 or step >= WorldData.STORY.size():
		return {}
	return WorldData.STORY[step]


## Where the current step wants the hero (for the dev autopilot and a future map marker), or INF.
func target_position() -> Vector3:
	var q := current()
	match String(q.get("type", "")):
		"talk":
			var u := _npc(String(q["npc"]))
			return u.position if u != null else Vector3.INF
		"kill":
			for t in q["targets"]:
				if not _killed.has(t):
					var b := _beast(String(t))
					if b != null and b.alive:
						return b.position
		"reach":
			var pl := WorldLayout.place(String(q["place"]))
			if not pl.is_empty():
				var c: Vector2 = pl.get("entry_n", pl["c"])
				return Vector3(c.x, 0, c.y)
	return Vector3.INF


func _npc(npc_id: String) -> Unit:
	for r in hub.regions:
		if r is PlaceRegion and (r as PlaceRegion).npcs.has(npc_id):
			return (r as PlaceRegion).npcs[npc_id]
	return null


func _beast(beast_id: String) -> Unit:
	for r in hub.regions:
		if r is PlaceRegion and (r as PlaceRegion).beasts.has(beast_id):
			return (r as PlaceRegion).beasts[beast_id]["unit"]
	return null


func _advance() -> void:
	var done := current()
	if done != {}:
		print("[story] completed: %s" % done["title"])
		_show_banner("Quest complete: " + String(done["title"]))
	step += 1
	_killed.clear()
	progressed.emit(step)
	_refresh()
	if current() != {}:
		get_tree().create_timer(2.5).timeout.connect(func():
			if is_instance_valid(self) and current() != {}:
				_show_banner("New quest: " + String(current()["title"])))


func _on_beast_slain(bid: String) -> void:
	var q := current()
	if String(q.get("type", "")) != "kill" or not bid in q["targets"]:
		return
	_killed[bid] = true
	_refresh()
	if q["targets"].all(func(t): return _killed.has(t)):
		_advance()


func _process(delta: float) -> void:
	if hub == null or hub.player == null:
		return
	if _banner_t > 0.0:
		_banner_t -= delta
		_banner.modulate.a = clampf(_banner_t, 0.0, 1.0)
	hub.dialog_open = hub.dialog_open or _dialog_open
	var q := current()
	_prompt.visible = false
	match String(q.get("type", "")):
		"talk":
			var u := _npc(String(q["npc"]))
			_place_marker(u)
			if u != null and not _dialog_open and hub.player.alive and hub.player.position.distance_to(u.position) < 5.0:
				_prompt.text = "[F]  Talk to %s" % u.unit_name
				_prompt.visible = true
		"reach":
			_place_marker(null)
			for r in hub.regions:
				if r is PlaceRegion and (r as PlaceRegion).id == String(q["place"]) and (r as WorldRegion).in_area(hub.player.position):
					_advance()
		_:
			_place_marker(null)


## Press F next to the NPC (also used by the dev autopilot).
func talk() -> bool:
	var q := current()
	if String(q.get("type", "")) != "talk" or _dialog_open:
		return false
	var u := _npc(String(q["npc"]))
	if u == null or hub.player.position.distance_to(u.position) > 5.5:
		return false
	_pages = q["pages"]
	_page = 0
	_dlg_name.text = u.unit_name
	_show_page()
	_dialog.visible = true
	_dialog_open = true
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
		_show_page()
		return
	_dialog.visible = false
	_dialog_open = false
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


func _refresh() -> void:
	var q := current()
	_tracker.visible = q != {}
	if q == {}:
		return
	_title.text = String(q["title"])
	var line := "• " + String(q["goal"])
	if String(q["type"]) == "kill":
		for t in q["targets"]:
			var b := _beast(String(t))
			line += "\n   %s %s" % ["✓" if _killed.has(t) else "–", b.unit_name if b != null else String(t)]
	_goal.text = line


func _show_banner(text: String) -> void:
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
