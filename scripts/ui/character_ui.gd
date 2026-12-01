class_name CharacterUI
extends CanvasLayer
## C: the character window. Level, XP, the hero's stats (Progression.hero_stats of the level and the worn items),
## derived numbers, armour, gear score and effective level (docs/GEAR_PROGRESSION.md §2, §3). Opened by the
## HUD (the controller's C key); closes on C or Esc. Opening is blocked while a dialog or the map is up.

const SHOWN := ["str", "agi", "int", "sta", "spi"]
const NAMES := {"str": "Strength", "agi": "Agility", "int": "Intellect", "sta": "Stamina", "spi": "Spirit"}

var hub: Node                 # HubWorld
var root: Control
var _label: RichTextLabel
var _t := 0.0


func setup(world: Node) -> void:
	hub = world
	layer = 6
	_build()
	root.visible = false


func is_open() -> bool:
	return root.visible


func toggle() -> void:
	var busy: bool = hub != null and (hub.dialog_open or hub.ui_blocked or hub.map_open or hub.inv_open)
	if root.visible or not busy:
		set_open(not root.visible)


func set_open(o: bool) -> void:
	root.visible = o
	if hub != null and "char_open" in hub:
		hub.char_open = o
	if o:
		_refresh()


func _unhandled_input(ev: InputEvent) -> void:
	if not root.visible or not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	var key := (ev as InputEventKey).physical_keycode
	if key == KEY_C or key == KEY_ESCAPE:
		set_open(false)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if root.visible:
		_t += delta
		if _t >= 0.5:
			_t = 0.0
			_refresh()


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
	_label = RichTextLabel.new()
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.custom_minimum_size = Vector2(420, 0)
	_label.add_theme_font_override("normal_font", UITheme.body_font())
	_label.add_theme_font_size_override("normal_font_size", 17)
	_label.add_theme_color_override("default_color", UITheme.TEXT)
	vb.add_child(_label)
	var hint := UITheme.title("C or Esc close", 13, UITheme.GOLD_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(hint)


## The window's text: all numbers come from Progression (and the unit's stats, which come from it).
func text_for(u: Unit) -> String:
	var cid: String = u.class_id
	var c: Dictionary = GameData.CLASSES[cid]
	var worn := Wardrobe.worn_items()
	var lvl := int(HeroProgress.level) if HeroProgress.active else int(u.level)
	var s := Progression.hero_stats(cid, float(lvl), worn)
	var ref := Progression.reference_stats(cid, float(lvl))
	var gs := Progression.gear_score(worn)
	var eff := Progression.effective_level(float(lvl), Progression.hero_power_ratio(cid, float(lvl), worn))
	var xp_line := "Maximum level"
	if HeroProgress.active and lvl < Progression.LEVEL_CAP:
		var need := Progression.xp_to_next(lvl)
		xp_line = "%d / %d  (%d%%)" % [HeroProgress.xp, need, roundi(100.0 * HeroProgress.xp / maxf(need, 1))]
	elif not HeroProgress.active:
		xp_line = "(not tracked in this mode)"
	var L := []
	L.append("[b]%s[/b]  %s · Level %d" % [u.unit_name, c["name"], lvl])
	L.append("Experience   %s" % xp_line)
	L.append("")
	L.append("[b]Stats[/b]")
	for k in SHOWN:
		if float(ref[k]) <= 0.0 and float(s[k]) <= 0.0:
			continue
		L.append("  %-10s %d" % [NAMES[k], roundi(float(s[k]))])
	L.append("")
	L.append("[b]Defence[/b]")
	L.append("  Max HP       %d" % int(u.max_hp))
	L.append("  Armour       %d  (-%.0f%% damage from level %d)" % [roundi(float(s["armor"])),
		Progression.mitigation(float(s["armor"]), float(lvl)) * 100.0, lvl])
	L.append("  Dodge        %.1f%%" % u.dodge)
	L.append("")
	L.append("[b]Gear[/b]")
	L.append("  Gear score       %.1f   (%d of %d slots worn)" % [gs, worn.size(), Progression.ARMOR_SLOTS.size()])
	L.append("  Effective level  %.1f" % eff)
	return "\n".join(L)


func _refresh() -> void:
	var u: Unit = hub.player if hub != null else null
	if u == null or u.class_id == "":
		_label.text = "No hero."
		return
	_label.text = text_for(u)
