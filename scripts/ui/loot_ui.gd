class_name LootUI
extends CanvasLayer
## Loot window (F near a corpse with loot): one row per dropped item (icon, name in rarity colour, item level),
## click a row to take that item into the bag, "Claim all" takes whatever fits. Not modal: the hero can still
## move, and walking out of range closes it (HubWorld._tick_loot). Esc / F / Close also close it.

var hub: Node                 # HubWorld
var root: Control
var drop: Dictionary = {}     # the HubWorld._drops entry shown: {"unit", "items", "node"}
var _list: VBoxContainer
var _title: Label


func setup(world: Node) -> void:
	hub = world
	layer = 6
	_build()
	root.visible = false


func is_open() -> bool:
	return root.visible


func open(dr: Dictionary) -> void:
	drop = dr
	root.visible = true
	refresh()


func close() -> void:
	root.visible = false
	drop = {}


func _unhandled_input(ev: InputEvent) -> void:
	if root.visible and ev is InputEventKey and ev.pressed and not ev.echo and (ev as InputEventKey).physical_keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


## Pure take-one logic: moves items[idx] into the bag; returns [taken (bool), items still on the corpse].
static func take_one(items: Array, idx: int) -> Array:
	var rest: Array = items.duplicate()
	if idx < 0 or idx >= rest.size():
		return [false, rest]
	var left := Wardrobe.take_into_bag([rest[idx]])
	if not left.is_empty():
		return [false, rest]
	rest.remove_at(idx)
	return [true, rest]


func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.theme()
	add_child(root)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.iron_panel_hud())
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = 180
	panel.offset_top = -170
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	vb.custom_minimum_size = Vector2(300, 0)
	panel.add_child(vb)
	var head := HBoxContainer.new()
	_title = UITheme.title("Loot", 24)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	var x := Button.new()
	x.text = "×"
	x.flat = true
	x.tooltip_text = "Close (F / Esc)"
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(28, 28)
	x.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	x.add_theme_font_size_override("font_size", 34)
	x.add_theme_color_override("font_color", Color(0.85, 0.72, 0.45))
	x.add_theme_color_override("font_hover_color", Color(1.0, 0.85, 0.5))
	x.add_theme_color_override("font_pressed_color", Color(1.0, 0.6, 0.4))
	x.pressed.connect(close)
	head.add_child(x)
	vb.add_child(head)
	vb.add_child(UITheme.divider())
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	vb.add_child(_list)
	var all := Button.new()
	all.text = "Claim all"
	all.pressed.connect(func(): hub.loot_take_all(drop))
	vb.add_child(all)
	var hint := UITheme.title("Click an item to take it · F or Esc close", 12, UITheme.GOLD_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(hint)


func refresh() -> void:
	for c in _list.get_children():
		c.queue_free()
	var items: Array = drop.get("items", [])
	if items.is_empty():
		close()
		return
	var u: Unit = drop.get("unit")
	_title.text = "Loot: %s" % (u.unit_name if is_instance_valid(u) else "corpse")
	for i in items.size():
		var inst := String(items[i])
		var p := Wardrobe.parse(inst)
		var it := Items.get_item(String(p["id"]))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var s := ItemSlot.new()
		s.custom_minimum_size = Vector2(48, 48)
		s.kind = "bag"
		s.set_item(inst)
		s.clicked.connect(func(_s): hub.loot_take(drop, i))
		row.add_child(s)
		var l := RichTextLabel.new()
		l.bbcode_enabled = true
		l.fit_content = true
		l.scroll_active = false
		l.custom_minimum_size = Vector2(220, 0)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		l.add_theme_font_override("normal_font", UITheme.body_font())
		l.add_theme_font_size_override("normal_font_size", 17)
		l.add_theme_color_override("default_color", UITheme.TEXT)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.text = "[color=#%s]%s[/color]\n[color=#b8a47a]Item level %d[/color]" % [
			ItemSlot.rarity_color_of(inst).lightened(0.25).to_html(false), it.get("name", String(p["id"])), int(p["ilvl"])]
		row.add_child(l)
		_list.add_child(row)
