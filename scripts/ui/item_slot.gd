class_name ItemSlot
extends Control
## One bag or equipment slot: an inset frame (UITheme.slot) edged in the item's rarity colour, the item's
## icon drawn in code (no image files: a garment's silhouette in its own colours, trims and details), a
## parchment tooltip; click it or drag it to another slot.

signal clicked(slot: ItemSlot)
signal dropped(from: ItemSlot, to: ItemSlot)

var kind := "bag"          # "bag" | "equip"
var index := -1            # bag slot number
var slot_name := ""        # equipment slot ("chest", "legs", ...)
var item := ""
var dimmed := false        # the hero can't wear this item: greyed, tooltip says so
var can_accept: Callable   # (from: ItemSlot, to: ItemSlot) -> bool
var _hover := false
var _dragging := false


func _init() -> void:
	custom_minimum_size = Vector2(58, 58)
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = " "      # (any text: the tooltip itself is _make_custom_tooltip)


func set_item(id: String) -> void:
	item = id
	queue_redraw()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_MOUSE_ENTER:
			_hover = true
			queue_redraw()
		NOTIFICATION_MOUSE_EXIT:
			_hover = false
			queue_redraw()
		NOTIFICATION_DRAG_END:
			_dragging = false


func _gui_input(ev: InputEvent) -> void:
	var mb := ev as InputEventMouseButton
	if mb == null or mb.pressed or not (mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
		return
	if _dragging:            # (the release that ends a drag is not a click)
		_dragging = false
		return
	if Rect2(Vector2.ZERO, size).has_point(mb.position):
		clicked.emit(self)
		accept_event()


func _get_drag_data(_at: Vector2) -> Variant:
	if item == "":
		return null
	var p := ItemSlot.new()
	p.item = item
	p.size = Vector2(52, 52)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.modulate = Color(1, 1, 1, 0.85)
	set_drag_preview(p)
	_dragging = true
	return {"slot": self}


func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.has("slot") and data["slot"] != self and can_accept.is_valid() \
		and bool(can_accept.call(data["slot"], self))


func _drop_data(_at: Vector2, data: Variant) -> void:
	dropped.emit(data["slot"], self)


func _make_custom_tooltip(_for_text: String) -> Object:
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.custom_minimum_size = Vector2(300, 0)
	l.add_theme_font_override("normal_font", UITheme.body_font())
	l.add_theme_font_override("bold_font", UITheme.title_font())
	l.add_theme_font_size_override("normal_font_size", 16)
	l.add_theme_font_size_override("bold_font_size", 17)
	l.add_theme_color_override("default_color", UITheme.INK)
	if item == "":
		var nm: String = Items.SLOT_NAMES.get(slot_name, "")
		if kind == "equip":
			var has_items := Items.ITEMS.values().any(func(it): return it["slot"] == slot_name)
			l.text = "[b]%s[/b]\n%s" % [nm, "Empty. Click a %s item in the bag to wear it." % nm.to_lower() if has_items
				else "Empty. No %s pieces yet: the 3D armour pieces come next." % nm.to_lower()]
		else:
			return null
	else:
		var inst := Wardrobe.parse(item)
		var it := Items.get_item(String(inst["id"]))
		var rc := rarity_color_of(item).darkened(0.35)
		l.text = "[b][color=#%s]%s[/color][/b]\n%s · %s\n%s · Item level %d\n[i]%s[/i]\n\n%s" % [rc.to_html(false), it["name"],
			Items.SLOT_NAMES.get(it["slot"], ""), it["type"], String(inst["rarity"]).capitalize(), int(inst["ilvl"]), it["desc"],
			"Click to take it off." if kind == "equip" else "Click to wear it."]
		var sl := _stat_lines(item)
		if sl != "":      # (the numbers sit between the description and the click hint)
			var at := l.text.rfind("\n\n")
			l.text = l.text.substr(0, at) + "\n\n" + sl + l.text.substr(at)
		if dimmed:
			l.text += "\n[color=#b03a2e]Can't wear: %s[/color]" % Items.armor_type_of(Wardrobe.base_id(item)).capitalize()
	return l


const STAT_NAMES := {"armor": "Armour", "str": "Strength", "agi": "Agility", "int": "Intellect", "sta": "Stamina", "spi": "Spirit"}


## Stats of one item instance for the hero's class (Progression.item_stats), as {stat: value}.
static func stats_of(inst: String) -> Dictionary:
	if inst == "":
		return {}
	var p := Wardrobe.parse(inst)
	var it := Items.get_item(String(p["id"]))
	if it.is_empty() or not GameData.CLASSES.has(Wardrobe.hero_class):
		return {}
	return Progression.item_stats({"slot": it["slot"], "ilvl": p["ilvl"], "rarity": p["rarity"]}, Wardrobe.hero_class)


## Tooltip lines "+N Stat" (nonzero stats, armour first), each with a green/red difference to what is worn in
## the same slot (bag items only; the worn item itself has nothing to compare with).
func _stat_lines(inst: String) -> String:
	var st := stats_of(inst)
	if st.is_empty():
		return ""
	var cmp := {}
	if kind == "bag":
		cmp = stats_of(String(Wardrobe.worn.get(Items.slot_of(Wardrobe.base_id(inst)), "")))
	var lines := []
	for k in ["armor", "str", "agi", "int", "sta", "spi"]:
		var v := roundi(float(st.get(k, 0.0)))
		var w := roundi(float(cmp.get(k, 0.0)))
		if v == 0 and w == 0:
			continue
		var line := "+%d %s" % [v, STAT_NAMES[k]]
		if kind == "bag" and not cmp.is_empty() and v != w:
			line += "  [color=#%s](%s%d)[/color]" % ["2e7d32" if v > w else "b03a2e", "+" if v > w else "", v - w]
		lines.append(line)
	return "\n".join(lines)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_style_box(UITheme.slot(), r)
	if item != "":
		var rc := rarity_color_of(item)
		draw_rect(r.grow(-3), Color(rc, 0.75) if not dimmed else Color(0.45, 0.45, 0.45, 0.8), false, 2.0)
		draw_icon(self, r.grow(-8), item)
		if dimmed:      # (can't wear it: a grey veil over the icon)
			draw_rect(r.grow(-8), Color(0.3, 0.3, 0.3, 0.6))
	elif kind == "equip":
		draw_ghost(self, r.grow(-12), slot_name)
	if _hover:
		draw_rect(r.grow(-3), Color(1, 0.9, 0.6, 0.14))


# ------------------------------------------------------------------ drawn icons

const _SHIRT := [Vector2(0.40, 0.12), Vector2(0.20, 0.17), Vector2(0.05, 0.52), Vector2(0.17, 0.58),
	Vector2(0.28, 0.36), Vector2(0.28, 0.88), Vector2(0.72, 0.88), Vector2(0.72, 0.36), Vector2(0.83, 0.58),
	Vector2(0.95, 0.52), Vector2(0.80, 0.17), Vector2(0.60, 0.12), Vector2(0.5, 0.2)]
const _TROUSERS := [Vector2(0.28, 0.1), Vector2(0.72, 0.1), Vector2(0.77, 0.92), Vector2(0.56, 0.92),
	Vector2(0.5, 0.42), Vector2(0.44, 0.92), Vector2(0.23, 0.92)]


static func _pts(r: Rect2, pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(r.position + Vector2(p) * r.size)
	return out


## A shape filled with its colour lit from the top left (a painted look), outlined in black.
static func _shape(ci: CanvasItem, r: Rect2, pts: Array, c: Color, outline := true) -> void:
	var p := _pts(r, pts)
	var cols := PackedColorArray()
	for q in pts:
		var v := Vector2(q)
		cols.append(c.lightened(clampf(0.28 * (1.0 - v.y) + 0.12 * (0.5 - v.x), -0.2, 0.4)).darkened(clampf(0.3 * (v.y - 0.5), 0.0, 0.3)))
	ci.draw_polygon(p, cols)
	if outline:
		p.append(p[0])
		ci.draw_polyline(p, Color(0, 0, 0, 0.85), 1.6, true)


static func _line(ci: CanvasItem, r: Rect2, pts: Array, c: Color, w := 2.0) -> void:
	ci.draw_polyline(_pts(r, pts), c, w, true)


## Rarity colour of an item instance string ("id@ilvl:rarity" or a plain id).
static func rarity_color_of(inst: String) -> Color:
	return Items.RARITY.get(String(Wardrobe.parse(inst)["rarity"]), Items.RARITY["common"])


static func draw_icon(ci: CanvasItem, r: Rect2, id: String) -> void:
	id = Wardrobe.base_id(id)
	var ic: Dictionary = Items.get_item(id).get("icon", {})
	var main: Color = ic.get("main", Color.GRAY)
	var second: Color = ic.get("second", main.darkened(0.3))
	var trim: Color = ic.get("trim", Color(0.9, 0.7, 0.3))
	var lw := maxf(1.5, r.size.x / 26.0)
	match String(ic.get("shape", "tunic")):
		"blade":        # (a weapon: a blade on the diagonal, a crossguard, a grip)
			_shape(ci, r, [Vector2(0.78, 0.12), Vector2(0.84, 0.18), Vector2(0.3, 0.68), Vector2(0.24, 0.62)], main)
			_line(ci, r, [Vector2(0.2, 0.52), Vector2(0.46, 0.78)], trim, lw * 2.0)
			_line(ci, r, [Vector2(0.27, 0.7), Vector2(0.14, 0.86)], second, lw * 2.0)
		"cuirass":
			_shape(ci, r, _SHIRT, Color(0.32, 0.33, 0.38))                                   # mail sleeves
			var plate := [Vector2(0.29, 0.22), Vector2(0.71, 0.22), Vector2(0.73, 0.62), Vector2(0.5, 0.8), Vector2(0.27, 0.62)]
			_shape(ci, r, plate, main)
			var pp := plate.duplicate()
			pp.append(plate[0])
			_line(ci, r, pp, trim, lw * 1.3)
			_line(ci, r, [Vector2(0.5, 0.3), Vector2(0.5, 0.74)], main.darkened(0.35), lw * 0.7)   # the crease
			_shape(ci, r, [Vector2(0.34, 0.08), Vector2(0.66, 0.08), Vector2(0.7, 0.2), Vector2(0.5, 0.34), Vector2(0.3, 0.2)], second)
			_shape(ci, r, [Vector2(0.5, 0.4), Vector2(0.55, 0.48), Vector2(0.5, 0.58), Vector2(0.45, 0.48)], trim)
		"robe":
			var robe := _SHIRT.duplicate()
			robe[5] = Vector2(0.22, 0.96)
			robe[6] = Vector2(0.78, 0.96)
			_shape(ci, r, robe, main)
			_line(ci, r, [Vector2(0.43, 0.2), Vector2(0.6, 0.55), Vector2(0.6, 0.95)], trim, lw)           # the wrap
			_shape(ci, r, [Vector2(0.28, 0.53), Vector2(0.72, 0.53), Vector2(0.73, 0.61), Vector2(0.27, 0.61)], ic.get("sash", Color.RED))
			_shape(ci, r, [Vector2(0.38, 0.1), Vector2(0.62, 0.1), Vector2(0.82, 0.19), Vector2(0.72, 0.33), Vector2(0.6, 0.26),
				Vector2(0.5, 0.36), Vector2(0.4, 0.26), Vector2(0.28, 0.33), Vector2(0.18, 0.19)], second)  # the mantle
			_line(ci, r, [Vector2(0.18, 0.19), Vector2(0.28, 0.33), Vector2(0.4, 0.26), Vector2(0.5, 0.36), Vector2(0.6, 0.26),
				Vector2(0.72, 0.33), Vector2(0.82, 0.19)], trim, lw * 0.8)
			for s in [-1.0, 1.0]:
				var x: float = 0.5 + s * 0.39
				_line(ci, r, [Vector2(x - 0.07 * s, 0.49), Vector2(x + 0.05 * s, 0.56)], trim, lw * 1.4)  # the cuffs
		"tunic":
			for s in [-1.0, 1.0]:            # the undershirt's long sleeves
				var a: float = 0.5 + s * 0.27
				_shape(ci, r, [Vector2(a, 0.3), Vector2(0.5 + s * 0.4, 0.36), Vector2(0.5 + s * 0.46, 0.62),
					Vector2(0.5 + s * 0.35, 0.66), Vector2(a, 0.44)], second)
			var t := [Vector2(0.40, 0.12), Vector2(0.20, 0.17), Vector2(0.12, 0.36), Vector2(0.24, 0.42), Vector2(0.28, 0.36),
				Vector2(0.27, 0.84), Vector2(0.33, 0.9), Vector2(0.39, 0.84), Vector2(0.45, 0.9), Vector2(0.5, 0.84),
				Vector2(0.55, 0.9), Vector2(0.61, 0.84), Vector2(0.67, 0.9), Vector2(0.73, 0.84),
				Vector2(0.72, 0.36), Vector2(0.76, 0.42), Vector2(0.88, 0.36), Vector2(0.80, 0.17), Vector2(0.60, 0.12), Vector2(0.5, 0.26)]
			_shape(ci, r, t, main)
			_shape(ci, r, [Vector2(0.27, 0.6), Vector2(0.73, 0.6), Vector2(0.73, 0.66), Vector2(0.27, 0.66)], trim)   # the belt
			_line(ci, r, [Vector2(0.46, 0.15), Vector2(0.54, 0.22)], Color(0.2, 0.12, 0.06), lw * 0.8)               # laces
			_line(ci, r, [Vector2(0.54, 0.15), Vector2(0.46, 0.22)], Color(0.2, 0.12, 0.06), lw * 0.8)
		"vestment":
			var v := _SHIRT.duplicate()
			v[5] = Vector2(0.24, 0.94)
			v[6] = Vector2(0.76, 0.94)
			_shape(ci, r, v, main)
			_shape(ci, r, [Vector2(0.43, 0.16), Vector2(0.57, 0.16), Vector2(0.57, 0.8), Vector2(0.5, 0.88), Vector2(0.43, 0.8)], second)
			_line(ci, r, [Vector2(0.43, 0.16), Vector2(0.43, 0.8), Vector2(0.5, 0.88), Vector2(0.57, 0.8), Vector2(0.57, 0.16)], trim, lw * 0.8)
			ci.draw_circle(r.position + Vector2(0.5, 0.36) * r.size, r.size.x * 0.045, trim)
			_line(ci, r, [Vector2(0.28, 0.56), Vector2(0.72, 0.56)], Color(0.72, 0.6, 0.38), lw * 1.3)              # the rope
			_line(ci, r, [Vector2(0.36, 0.56), Vector2(0.34, 0.78)], Color(0.72, 0.6, 0.38), lw * 0.8)
			for s in [-1.0, 1.0]:
				var x: float = 0.5 + s * 0.39
				_line(ci, r, [Vector2(x - 0.07 * s, 0.49), Vector2(x + 0.05 * s, 0.56)], second, lw * 1.5)
		"boots":
			var boot := [Vector2(0.3, 0.1), Vector2(0.62, 0.1), Vector2(0.66, 0.2), Vector2(0.6, 0.62), Vector2(0.7, 0.68),
				Vector2(0.9, 0.76), Vector2(0.92, 0.88), Vector2(0.3, 0.88), Vector2(0.28, 0.6), Vector2(0.24, 0.2)]
			_shape(ci, r, boot, main)
			_shape(ci, r, [Vector2(0.22, 0.08), Vector2(0.68, 0.08), Vector2(0.66, 0.2), Vector2(0.24, 0.2)], main.lightened(0.15))  # the cuff
			_shape(ci, r, [Vector2(0.28, 0.86), Vector2(0.93, 0.86), Vector2(0.93, 0.93), Vector2(0.28, 0.93)], trim)        # the sole
			if ic.has("panel"):              # (a panel down the shin, gold bands)
				_shape(ci, r, [Vector2(0.38, 0.22), Vector2(0.52, 0.22), Vector2(0.51, 0.6), Vector2(0.39, 0.6)], ic["panel"])
				for y in [0.2, 0.34, 0.46, 0.62]:
					_line(ci, r, [Vector2(0.27, y), Vector2(0.63, y)], second, lw * 1.2)
			else:
				for y in [0.34, 0.46]:
					_line(ci, r, [Vector2(0.27, y), Vector2(0.63, y)], main.darkened(0.45), lw * 0.8)
				_line(ci, r, [Vector2(0.34, 0.24), Vector2(0.45, 0.3), Vector2(0.56, 0.24)], second, lw * 1.3)   # paint
				_line(ci, r, [Vector2(0.36, 0.56), Vector2(0.45, 0.62), Vector2(0.54, 0.56)], second, lw * 1.3)
				_line(ci, r, [Vector2(0.62, 0.72), Vector2(0.82, 0.8)], second, lw * 1.1)
		"gloves":       # (a gauntlet, fingers up: a flared cuff, the hand, four fingers and the thumb)
			for k in 4:
				var x: float = 0.33 + k * 0.1
				var top: float = [0.2, 0.13, 0.15, 0.22][k]
				_shape(ci, r, [Vector2(x - 0.042, 0.46), Vector2(x - 0.042, top + 0.03), Vector2(x, top),
					Vector2(x + 0.042, top + 0.03), Vector2(x + 0.042, 0.46)], main)
				_line(ci, r, [Vector2(x - 0.03, top + 0.12), Vector2(x + 0.03, top + 0.12)], main.darkened(0.45), lw * 0.6)
			_shape(ci, r, [Vector2(0.32, 0.62), Vector2(0.18, 0.46), Vector2(0.19, 0.39), Vector2(0.25, 0.39),
				Vector2(0.35, 0.5)], main)                                                                        # the thumb
			_shape(ci, r, [Vector2(0.29, 0.44), Vector2(0.71, 0.44), Vector2(0.7, 0.7), Vector2(0.31, 0.7)], main)    # the hand
			_shape(ci, r, [Vector2(0.31, 0.68), Vector2(0.69, 0.68), Vector2(0.8, 0.93), Vector2(0.2, 0.93)],
				main.lightened(0.12))                                                                              # the cuff
			if ic.has("panel"):              # (an enamel panel down the cuff, gold bands)
				_shape(ci, r, [Vector2(0.44, 0.72), Vector2(0.56, 0.72), Vector2(0.58, 0.88), Vector2(0.42, 0.88)], ic["panel"])
				for y in [0.46, 0.69, 0.91]:
					_line(ci, r, [Vector2(0.3 - (y - 0.69) * 0.4, y), Vector2(0.7 + (y - 0.69) * 0.4, y)], second, lw * 1.2)
			else:
				_line(ci, r, [Vector2(0.21, 0.91), Vector2(0.79, 0.91)], second, lw * 1.2)                          # the cuff's rim
				_line(ci, r, [Vector2(0.38, 0.52), Vector2(0.5, 0.6), Vector2(0.62, 0.52)], second, lw * 1.2)       # paint
				_line(ci, r, [Vector2(0.31, 0.69), Vector2(0.69, 0.69)], trim, lw)
		"helmet":       # (a closed greathelm from the front: dome, gold brow and face bar, glowing eye slots, a spike)
			_shape(ci, r, [Vector2(0.5, 0.06), Vector2(0.56, 0.24), Vector2(0.44, 0.24)], trim)
			_shape(ci, r, [Vector2(0.22, 0.4), Vector2(0.3, 0.24), Vector2(0.5, 0.18), Vector2(0.7, 0.24), Vector2(0.78, 0.4),
				Vector2(0.78, 0.7), Vector2(0.62, 0.82), Vector2(0.5, 0.94), Vector2(0.38, 0.82), Vector2(0.22, 0.7)], main)
			_line(ci, r, [Vector2(0.22, 0.4), Vector2(0.78, 0.4)], trim, lw * 1.8)
			_line(ci, r, [Vector2(0.5, 0.2), Vector2(0.5, 0.92)], trim, lw * 1.8)
			_line(ci, r, [Vector2(0.22, 0.7), Vector2(0.38, 0.82), Vector2(0.5, 0.94), Vector2(0.62, 0.82), Vector2(0.78, 0.7)], trim, lw * 1.4)
			for sd in [-1.0, 1.0]:
				_shape(ci, r, [Vector2(0.5 + sd * 0.07, 0.45), Vector2(0.5 + sd * 0.2, 0.43), Vector2(0.5 + sd * 0.2, 0.5),
					Vector2(0.5 + sd * 0.07, 0.52)], Color(0.03, 0.03, 0.04))
				_shape(ci, r, [Vector2(0.5 + sd * 0.11, 0.46), Vector2(0.5 + sd * 0.17, 0.455), Vector2(0.5 + sd * 0.17, 0.495),
					Vector2(0.5 + sd * 0.11, 0.5)], second, false)
		"hood":         # (from the front: the cowl, the face opening edged in a band, the dark inside, a gem over the brow)
			_shape(ci, r, [Vector2(0.5, 0.05), Vector2(0.68, 0.11), Vector2(0.8, 0.28), Vector2(0.85, 0.55), Vector2(0.88, 0.82),
				Vector2(0.74, 0.95), Vector2(0.26, 0.95), Vector2(0.12, 0.82), Vector2(0.15, 0.55), Vector2(0.2, 0.28),
				Vector2(0.32, 0.11)], main)
			var face := [Vector2(0.5, 0.17), Vector2(0.65, 0.25), Vector2(0.72, 0.45), Vector2(0.7, 0.7), Vector2(0.6, 0.88),
				Vector2(0.4, 0.88), Vector2(0.3, 0.7), Vector2(0.28, 0.45), Vector2(0.35, 0.25), Vector2(0.5, 0.17)]
			_line(ci, r, face, second, lw * 4.0)
			var inner := []
			for q in face:
				inner.append(Vector2(0.5, 0.52) + (q - Vector2(0.5, 0.52)) * 0.84)
			_shape(ci, r, inner, Color(0.04, 0.03, 0.05), false)
			_line(ci, r, face, trim, lw)
			_shape(ci, r, [Vector2(0.5, 0.1), Vector2(0.55, 0.17), Vector2(0.5, 0.24), Vector2(0.45, 0.17)], trim)
		"belt":         # (from the front: tassets either side, a chevron plate down the middle, the band, a diamond)
			for sd in [-1.0, 1.0]:
				_shape(ci, r, [Vector2(0.5 + sd * 0.2, 0.36), Vector2(0.5 + sd * 0.4, 0.36), Vector2(0.5 + sd * 0.44, 0.8),
					Vector2(0.5 + sd * 0.3, 0.84), Vector2(0.5 + sd * 0.22, 0.78)], main)
			_shape(ci, r, [Vector2(0.33, 0.38), Vector2(0.67, 0.38), Vector2(0.62, 0.72), Vector2(0.5, 0.92),
				Vector2(0.38, 0.72)], main.darkened(0.1))
			_line(ci, r, [Vector2(0.36, 0.52), Vector2(0.5, 0.62), Vector2(0.64, 0.52)], second, lw * 1.6)   # the chevron
			_shape(ci, r, [Vector2(0.1, 0.24), Vector2(0.9, 0.24), Vector2(0.9, 0.38), Vector2(0.1, 0.38)], main)
			_line(ci, r, [Vector2(0.1, 0.24), Vector2(0.9, 0.24)], trim, lw * 1.2)
			_line(ci, r, [Vector2(0.1, 0.38), Vector2(0.9, 0.38)], trim, lw * 1.2)
			_shape(ci, r, [Vector2(0.5, 0.16), Vector2(0.58, 0.31), Vector2(0.5, 0.46), Vector2(0.42, 0.31)], trim)   # the buckle
			_shape(ci, r, [Vector2(0.5, 0.23), Vector2(0.54, 0.31), Vector2(0.5, 0.39), Vector2(0.46, 0.31)], second)
		"pauldrons":    # (the pair from the front: a collar fin by the neck, a dome leaning out over a flanged rim)
			for sd in [-1.0, 1.0]:
				_shape(ci, r, [Vector2(0.5 + sd * 0.06, 0.6), Vector2(0.5 + sd * 0.05, 0.2), Vector2(0.5 + sd * 0.12, 0.13),
					Vector2(0.5 + sd * 0.17, 0.5)], trim)                                                         # the collar
				var c := Vector2(0.5 + sd * 0.27, 0.6)
				var rot: float = sd * 0.5
				var dome := []
				for k in 13:
					var a: float = PI * float(k) / 12.0
					dome.append(c + Vector2(cos(a) * 0.22, -sin(a) * 0.3).rotated(rot))
				_shape(ci, r, dome, main)
				_line(ci, r, [dome[0], dome[12]], trim, lw * 2.4)                                               # the flange
				var wave := []
				for k in 9:
					var x: float = -0.16 + 0.04 * float(k)
					wave.append(c + Vector2(x, -0.07 + 0.025 * sin(float(k) * 1.6)).rotated(rot))
				_line(ci, r, wave, second, lw * 1.2)                                                             # paint
		"softboots":
			var sb := [Vector2(0.32, 0.18), Vector2(0.6, 0.18), Vector2(0.6, 0.62), Vector2(0.72, 0.7), Vector2(0.88, 0.76),
				Vector2(0.9, 0.88), Vector2(0.32, 0.88), Vector2(0.3, 0.6)]
			_shape(ci, r, sb, main)
			_shape(ci, r, [Vector2(0.28, 0.14), Vector2(0.64, 0.14), Vector2(0.63, 0.3), Vector2(0.29, 0.3)], second)   # the cuff
			_shape(ci, r, [Vector2(0.3, 0.86), Vector2(0.91, 0.86), Vector2(0.91, 0.92), Vector2(0.3, 0.92)], Color(0.12, 0.08, 0.05))
			_line(ci, r, [Vector2(0.29, 0.3), Vector2(0.63, 0.3)], trim, lw)
			_line(ci, r, [Vector2(0.56, 0.4), Vector2(0.62, 0.5), Vector2(0.56, 0.6)], trim, lw * 0.9)   # laces / strap
			_line(ci, r, [Vector2(0.66, 0.68), Vector2(0.8, 0.74)], trim, lw * 0.9)
		"trousers", "wraps":
			_shape(ci, r, _TROUSERS, main)
			_shape(ci, r, [Vector2(0.28, 0.1), Vector2(0.72, 0.1), Vector2(0.725, 0.17), Vector2(0.275, 0.17)], second)
			if ic.get("shape") == "wraps":
				for k in 5:
					var y: float = 0.62 + k * 0.06
					_line(ci, r, [Vector2(0.255, y), Vector2(0.45, y + 0.03)], second, lw * 1.6)
					_line(ci, r, [Vector2(0.55, y), Vector2(0.75, y + 0.03)], second, lw * 1.6)
			else:
				_line(ci, r, [Vector2(0.235, 0.88), Vector2(0.44, 0.88)], trim, lw)
				_line(ci, r, [Vector2(0.56, 0.88), Vector2(0.765, 0.88)], trim, lw)
			_line(ci, r, [Vector2(0.5, 0.17), Vector2(0.5, 0.4)], main.darkened(0.4), lw * 0.6)


## A faint outline of what goes in an empty equipment slot.
static func draw_ghost(ci: CanvasItem, r: Rect2, slot: String) -> void:
	var c := Color(0.85, 0.78, 0.6, 0.16)
	var pts: Array = []
	match slot:
		"head":
			pts = [Vector2(0.2, 0.75), Vector2(0.22, 0.4), Vector2(0.35, 0.18), Vector2(0.5, 0.12), Vector2(0.65, 0.18),
				Vector2(0.78, 0.4), Vector2(0.8, 0.75), Vector2(0.62, 0.75), Vector2(0.6, 0.55), Vector2(0.4, 0.55), Vector2(0.38, 0.75)]
		"shoulders":
			pts = [Vector2(0.05, 0.7), Vector2(0.12, 0.35), Vector2(0.3, 0.22), Vector2(0.42, 0.3), Vector2(0.58, 0.3),
				Vector2(0.7, 0.22), Vector2(0.88, 0.35), Vector2(0.95, 0.7), Vector2(0.72, 0.55), Vector2(0.28, 0.55)]
		"chest":
			pts = _SHIRT
		"hands":
			pts = [Vector2(0.3, 0.9), Vector2(0.3, 0.45), Vector2(0.36, 0.15), Vector2(0.44, 0.15), Vector2(0.46, 0.4),
				Vector2(0.52, 0.1), Vector2(0.6, 0.12), Vector2(0.6, 0.42), Vector2(0.72, 0.35), Vector2(0.76, 0.45), Vector2(0.66, 0.9)]
		"waist":
			pts = [Vector2(0.08, 0.4), Vector2(0.92, 0.4), Vector2(0.92, 0.6), Vector2(0.08, 0.6)]
		"legs":
			pts = _TROUSERS
		"weapon":
			pts = [Vector2(0.78, 0.12), Vector2(0.86, 0.2), Vector2(0.3, 0.74), Vector2(0.2, 0.84), Vector2(0.16, 0.8), Vector2(0.26, 0.7)]
		"feet":
			pts = [Vector2(0.3, 0.1), Vector2(0.55, 0.1), Vector2(0.56, 0.6), Vector2(0.88, 0.72), Vector2(0.9, 0.9), Vector2(0.28, 0.9)]
	if pts.size() >= 3:
		ci.draw_colored_polygon(_pts(r, pts), c)
