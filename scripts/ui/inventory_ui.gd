class_name InventoryUI
extends CanvasLayer
## I: the character window. The hero in the middle (drag to turn them) between their equipment slots,
## the bag on the right. Click an item (or drag it onto a slot) to wear it; click a worn item to take it
## off. Outfit pieces are painted on the hero's body (Items): each outfit is a top and leggings, worn on
## their own or mixed with another outfit's. The hero in the world changes with them.

const LEFT_SLOTS := ["head", "shoulders", "chest", "hands"]
const RIGHT_SLOTS := ["waist", "legs", "feet", "weapon"]

var hub: Node                 # HubWorld (null in a bare dev scene)
var root: Control
var _equip := {}              # slot -> ItemSlot
var _bag: Array = []          # ItemSlot per bag slot
var _vp: SubViewport
var _pivot: Node3D
var _model: CharModel
var _model_body := ""
var _yaw := 0.0
var _turning := false
var _worn_label: RichTextLabel
var _body_btns := {}


func setup(world: Node) -> void:
	hub = world
	layer = 6
	Wardrobe.ensure_loaded()
	_build()
	root.visible = false


func is_open() -> bool:
	return root.visible


func toggle() -> void:
	set_open(not root.visible)


func set_open(o: bool) -> void:
	root.visible = o
	if hub != null and "inv_open" in hub:
		hub.inv_open = o
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if o else SubViewport.UPDATE_DISABLED
	if o:
		_refresh()


func _unhandled_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	var key := (ev as InputEventKey).physical_keycode
	var busy: bool = hub != null and (hub.dialog_open or hub.ui_blocked or hub.map_open)
	if key == KEY_I and (root.visible or not busy):
		toggle()
		get_viewport().set_input_as_handled()
	elif key == KEY_ESCAPE and root.visible:
		set_open(false)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if root.visible and _pivot != null:
		_pivot.rotation.y = PI + _yaw


# ------------------------------------------------------------------ building

func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UITheme.theme()
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.iron_panel())
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	# header
	var head := HBoxContainer.new()
	head.add_child(UITheme.title("Character", 28))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(func(): set_open(false))
	head.add_child(close)
	vb.add_child(head)
	vb.add_child(UITheme.divider())
	var main := HBoxContainer.new()
	main.add_theme_constant_override("separation", 22)
	vb.add_child(main)
	# equipment: slots either side of the hero
	var eq := VBoxContainer.new()
	eq.add_theme_constant_override("separation", 8)
	main.add_child(eq)
	eq.add_child(UITheme.title("Equipment", 19, UITheme.GOLD_DIM))
	var doll := HBoxContainer.new()
	doll.add_theme_constant_override("separation", 12)
	eq.add_child(doll)
	doll.add_child(_slot_column(LEFT_SLOTS))
	doll.add_child(_preview())
	doll.add_child(_slot_column(RIGHT_SLOTS))
	var bodies := HBoxContainer.new()
	bodies.alignment = BoxContainer.ALIGNMENT_CENTER
	bodies.add_theme_constant_override("separation", 8)
	var bl := Label.new()
	bl.text = "Body:"
	bodies.add_child(bl)
	for b in ["Male", "Female"]:
		var btn := Button.new()
		btn.text = b
		btn.toggle_mode = true
		btn.pressed.connect(_on_body.bind(b))
		_body_btns[b] = btn
		bodies.add_child(btn)
	eq.add_child(bodies)
	# divider
	var vline := ColorRect.new()
	vline.color = Color(0.6, 0.48, 0.26, 0.6)
	vline.custom_minimum_size = Vector2(2, 0)
	main.add_child(vline)
	# the bag
	var bagv := VBoxContainer.new()
	bagv.add_theme_constant_override("separation", 8)
	main.add_child(bagv)
	bagv.add_child(UITheme.title("Bag", 19, UITheme.GOLD_DIM))
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	bagv.add_child(grid)
	for i in Wardrobe.BAG_SIZE:
		var s := ItemSlot.new()
		s.kind = "bag"
		s.index = i
		_hook(s)
		grid.add_child(s)
		_bag.append(s)
	bagv.add_child(UITheme.divider())
	_worn_label = RichTextLabel.new()
	_worn_label.bbcode_enabled = true
	_worn_label.fit_content = true
	_worn_label.scroll_active = false
	_worn_label.custom_minimum_size = Vector2(380, 0)
	_worn_label.add_theme_font_size_override("normal_font_size", 16)
	_worn_label.add_theme_color_override("default_color", UITheme.TEXT)
	bagv.add_child(_worn_label)
	var hint := UITheme.title("Click to wear or take off  ·  Drag items between slots  ·  Drag the hero to turn  ·  I or Esc close",
		13, UITheme.GOLD_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(hint)


func _slot_column(slots: Array) -> Control:
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 4)
	for sl in slots:
		var s := ItemSlot.new()
		s.kind = "equip"
		s.slot_name = sl
		s.custom_minimum_size = Vector2(64, 64)
		_hook(s)
		_equip[sl] = s
		col.add_child(s)
		var l := Label.new()
		l.text = Items.SLOT_NAMES[sl]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", UITheme.GOLD_DIM)
		col.add_child(l)
	return col


func _hook(s: ItemSlot) -> void:
	s.clicked.connect(_on_click)
	s.dropped.connect(_on_drop)
	s.can_accept = _can_drop


## The hero, lit like a portrait, in a framed window of their own (own 3D world).
func _preview() -> Control:
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UITheme.slot())
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = Vector2(300, 450)
	svc.mouse_filter = Control.MOUSE_FILTER_STOP
	svc.gui_input.connect(_on_preview_input)
	frame.add_child(svc)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	svc.add_child(_vp)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.58, 0.62)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	_vp.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-32), deg_to_rad(28), 0)
	key.light_energy = 1.25
	_vp.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation = Vector3(deg_to_rad(-20), deg_to_rad(160), 0)
	rim.light_energy = 0.55
	rim.light_color = Color(1.0, 0.82, 0.6)
	_vp.add_child(rim)
	var cam := Camera3D.new()
	cam.fov = 30
	cam.position = Vector3(0, 0.98, 3.75)
	cam.look_at_from_position(cam.position, Vector3(0, 0.92, 0))
	_vp.add_child(cam)
	_pivot = Node3D.new()
	_vp.add_child(_pivot)
	return frame


func _on_preview_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_turning = (ev as InputEventMouseButton).pressed
	elif ev is InputEventMouseMotion and _turning:
		_yaw += (ev as InputEventMouseMotion).relative.x * 0.012


# ------------------------------------------------------------------ state

func _refresh() -> void:
	for i in _bag.size():
		(_bag[i] as ItemSlot).set_item(String(Wardrobe.bag[i]))
		(_bag[i] as ItemSlot).dimmed = Wardrobe.valid(Wardrobe.bag[i]) and not Wardrobe.can_wear(Wardrobe.bag[i], Wardrobe.hero_class)
	for sl in _equip:
		(_equip[sl] as ItemSlot).set_item(String(Wardrobe.worn.get(sl, "")))
		(_equip[sl] as ItemSlot).dimmed = Wardrobe.valid(Wardrobe.worn.get(sl, "")) and not Wardrobe.can_wear(Wardrobe.worn.get(sl, ""), Wardrobe.hero_class)
	for b in _body_btns:      # (a hero with a race has their body; the toggle is for heroes made before races)
		(_body_btns[b] as Button).button_pressed = b == Wardrobe.body
		(_body_btns[b] as Button).get_parent().visible = Races.player.is_empty()
	var look := Wardrobe.look()
	var parts := []
	look["weapon"] = Wardrobe.base_id(String(Wardrobe.worn.get("weapon", "")))
	for part in ["head", "shoulders", "chest", "hands", "waist", "legs", "feet", "weapon"]:
		var id := String(look.get(part, ""))
		if id != "":
			parts.append("%s: [color=#%s]%s[/color]" % [Items.SLOT_NAMES[part], Items.rarity_color(id).to_html(false),
				Items.get_item(id)["name"]])
	_worn_label.text = "Wearing: " + ("  ·  ".join(parts) if not parts.is_empty() else "nothing from the bag")
	if String(Races.player.get("race", "human")) == "orc" or (Races.player.get("race", "") == "elf" and not CharModel.elf_dressed_available()):
		_worn_label.text += "\n[color=#c9a66b]Outfit pieces show on Human heroes for now; Elf fittings come next.[/color]"
	_update_model()


func _update_model() -> void:
	if not CharModel.dressed_available():
		return
	var look := Wardrobe.look()
	var race := String(Races.player.get("race", "human"))
	if not Races.player.is_empty():
		look["body"] = Races.player["sex"]
	var key := race + ":" + String(look["body"]) + ":" + Appearance.encode(Races.player.get("look", {}))
	if _model == null or _model_body != key:
		if _model != null:
			_model.queue_free()
		if race == "orc" or (race == "elf" and not CharModel.elf_dressed_available()):   # (no fittings: the class's look)
			var cid := Wardrobe.hero_class if hub == null or hub.player == null else String(hub.player.class_id)
			var sk: Dictionary = HeroRig.SKINS.get(cid, HeroRig.SKINS["warden"])
			var opts: Dictionary = (sk["opts"] as Dictionary).duplicate()
			if race == "orc":
				opts["skin_tint"] = Races.ORC_SKIN
			else:
				opts.erase("skin_tint")
			_model = CharModel.create(race.capitalize() + "_" + String(look["body"]), sk["outfit"], opts)
		else:
			look["race"] = race
			look["look"] = Races.player.get("look", {})
			_model = CharModel.create_dressed(look)
		_model_body = key
		_pivot.add_child(_model)
		_model.play_loop("Idle")
	else:
		_model.set_outfit(look)


func _changed() -> void:
	_refresh()
	if hub != null and hub.has_method("set_player_class") and hub.player != null:
		hub.set_player_class(hub.player.class_id, true)    # (the hero in the world changes clothes)


func _on_click(s: ItemSlot) -> void:
	if s.item == "":
		return
	var ok := Wardrobe.equip(s.index) if s.kind == "bag" else Wardrobe.unequip(s.slot_name)
	if ok:
		_changed()


func _can_drop(from: ItemSlot, to: ItemSlot) -> bool:
	if from.kind == "bag" and to.kind == "bag":
		return true
	if from.kind == "bag" and to.kind == "equip":
		return Items.slot_of(Wardrobe.base_id(from.item)) == to.slot_name and Wardrobe.can_wear(from.item, Wardrobe.hero_class)
	if from.kind == "equip" and to.kind == "bag":
		return to.item == "" or Items.slot_of(Wardrobe.base_id(to.item)) == from.slot_name
	return false


func _on_drop(from: ItemSlot, to: ItemSlot) -> void:
	if from.kind == "bag" and to.kind == "bag":
		Wardrobe.move(from.index, to.index)
		_refresh()
		return
	var ok := false
	if from.kind == "bag" and to.kind == "equip":
		ok = Wardrobe.equip(from.index)
	elif from.kind == "equip" and to.kind == "bag":
		ok = Wardrobe.equip(to.index) if to.item != "" else Wardrobe.unequip(from.slot_name, to.index)
	if ok:
		_changed()


func _on_body(b: String) -> void:
	Wardrobe.set_body(b)
	_changed()
