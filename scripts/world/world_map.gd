class_name WorldMap
extends CanvasLayer
## The island's map, painted from the terrain as it was built: sea (shallow turquoise to deep blue),
## sandy beaches, grass shaded by the hills, rock on the steep slopes, every generated tree as a crown,
## and the roads, places and their names on top. Two views of it:
##   the minimap   a round window in the top-right corner, north up, the hero's arrow in the middle and
##                 the quest marker (pinned to the rim when it's out of view)
##   the full map  M (or Esc to close): the whole island; mouse wheel zooms, dragging pans
## All positions are hub-local x/z.

const RES := 2.0                 # metres per map pixel (one terrain vertex)
const MINI := 190.0              # minimap diameter (px)
const MINI_SPAN := 95.0          # metres from the minimap's centre to its rim
const SEA_SHALLOW := Color(0.45, 0.78, 0.74)
const SEA_DEEP := Color(0.11, 0.32, 0.5)
const SAND := Color(0.86, 0.76, 0.54)
const GRASS := Color(0.42, 0.6, 0.27)
const GRASS_HIGH := Color(0.6, 0.66, 0.36)
const DIRT := Color(0.55, 0.42, 0.27)
const ROCK := Color(0.52, 0.5, 0.46)
const TREE := Color(0.16, 0.33, 0.14)
const ROAD := Color(0.78, 0.64, 0.42)

var hub: HubWorld
var rect := Rect2()              # the hub-local area the map image covers
var tex: ImageTexture
var _mini: Control
var _mini_mat: ShaderMaterial
var _full: Control
var _canvas: Control             # the full map's drawing surface
var _zoom := 1.0
var _pan := Vector2.ZERO         # hub-local x/z at the view's centre
var _dragging := false
var _labels: Array = []          # [Vector2 position, name, size]


func setup(world: HubWorld) -> void:
	hub = world
	layer = 5
	_paint()
	_labels = _place_labels()
	_build_mini()
	_build_full()
	# The quest tracker moves down out of the minimap's way
	if hub.quests != null and hub.quests._tracker != null:
		hub.quests._tracker.offset_top = 16.0 + MINI + 22.0
	if "--map" in OS.get_cmdline_user_args():   # (dev: open the full map, e.g. for a screenshot)
		get_tree().create_timer(2.0).timeout.connect(toggle)


# ------------------------------------------------------------------ painting the map image

func _paint() -> void:
	var t: WorldTerrain = hub.terrain
	var full := t._map_rect
	# Crop to the island and a band of sea round it (the lava and the Outpost north of it stay off the map)
	var land := Rect2()
	var first := true
	for gz in t._map_h:
		var lz := full.position.y + gz * WorldTerrain.SPACING
		if lz < WorldLayout.LAND_Z - 8.0:
			continue
		for gx in t._map_w:
			if t._hgt[gz * t._map_w + gx] >= WorldLayout.SEA_Y:
				var q := Vector2(full.position.x + gx * WorldTerrain.SPACING, lz)
				land = Rect2(q, Vector2.ZERO) if first else land.expand(q)
				first = false
	rect = land.grow(70.0).intersection(full)
	rect.position.y = maxf(rect.position.y, WorldLayout.LAND_Z - 40.0)
	rect.size.y = minf(rect.size.y, full.end.y - rect.position.y)
	var w := int(rect.size.x / RES)
	var h := int(rect.size.y / RES)
	var ox := int((rect.position.x - full.position.x) / WorldTerrain.SPACING)
	var oz := int((rect.position.y - full.position.y) / WorldTerrain.SPACING)
	var data := PackedByteArray()
	data.resize(w * h * 3)
	var light := Vector3(-0.55, 0.62, -0.55).normalized()   # (from the north-west, as maps are lit)
	for py in h:
		var gz := mini(oz + py, t._map_h - 1)
		for px in w:
			var gx := mini(ox + px, t._map_w - 1)
			var i := gz * t._map_w + gx
			var e := t._hgt[i]
			var z := rect.position.y + py * RES
			var x := rect.position.x + px * RES
			var c: Color
			if e < WorldLayout.SEA_Y or z < WorldLayout.LAND_Z - 8.0:   # (the map shows the lava as open sea)
				var depth := WorldLayout.SEA_Y - e if z >= WorldLayout.LAND_Z - 8.0 else 9.0
				c = SEA_SHALLOW.lerp(SEA_DEEP, smoothstep(0.1, 6.0, depth))
				if depth < 0.25:
					c = c.lerp(Color(0.9, 0.96, 0.92), 0.55)   # (surf along the beach)
			else:
				var ex := t._hgt[i + 1] if gx < t._map_w - 1 else e
				var ez := t._hgt[i + t._map_w] if gz < t._map_h - 1 else e
				var n := Vector3(e - ex, WorldTerrain.SPACING, e - ez).normalized()
				var shade := clampf(0.78 + (n.dot(light) - light.y) * 1.6, 0.45, 1.25)
				var slope := 1.0 - n.y
				var grass := clampf(t._cover[i], 0.0, 1.0)
				c = DIRT.lerp(GRASS.lerp(GRASS_HIGH, smoothstep(4.0, 26.0, e)), grass)
				if e < 0.6 and WorldLayout.walk_dist(x, z) > 20.0:
					c = SAND   # (the beach: low ground well away from the developed land)
				if slope > 0.12:
					c = c.lerp(ROCK, smoothstep(0.12, 0.3, slope))
				c = c * shade
			var j := (py * w + px) * 3
			data[j] = clampi(int(c.r * 255.0), 0, 255)
			data[j + 1] = clampi(int(c.g * 255.0), 0, 255)
			data[j + 2] = clampi(int(c.b * 255.0), 0, 255)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGB8, data)
	# Trees: a round crown each, darker below, lit on the north-west side
	for tr in hub.all_trees:
		var q: Vector2 = tr[0]
		var nm := String(tr[2])
		var r := float(tr[1]) * (4.0 if nm.contains("oak") or nm.contains("jungle") else 2.5) / RES
		if nm.contains("dead"):
			r *= 0.6
		var col := TREE if not nm.contains("dead") else Color(0.36, 0.3, 0.24)
		if nm.contains("birch"):
			col = Color(0.3, 0.48, 0.2)
		_disc(img, (q - rect.position) / RES + Vector2(0.6, 0.6), r, Color(0, 0, 0, 0.25))   # (shadow)
		_disc(img, (q - rect.position) / RES, r, col)
		_disc(img, (q - rect.position) / RES - Vector2(r, r) * 0.3, r * 0.45, col.lightened(0.18))
	img.generate_mipmaps()
	tex = ImageTexture.create_from_image(img)


static func _disc(img: Image, c: Vector2, r: float, col: Color) -> void:
	var x0 := maxi(0, int(c.x - r - 1.0))
	var x1 := mini(img.get_width() - 1, int(c.x + r + 1.0))
	var y0 := maxi(0, int(c.y - r - 1.0))
	var y1 := mini(img.get_height() - 1, int(c.y + r + 1.0))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var d := Vector2(x, y).distance_to(c)
			if d > r + 0.5:
				continue
			var a := col.a * clampf(r + 0.5 - d, 0.0, 1.0)
			img.set_pixel(x, y, img.get_pixel(x, y).lerp(Color(col.r, col.g, col.b), a))


## The names shown on the map: the places, the zones, the farm.
func _place_labels() -> Array:
	var out: Array = []
	for r in hub.regions:
		var wr := r as WorldRegion
		if wr.zone_name == "":
			continue
		var c := Vector2(wr.position.x, wr.position.z)
		out.append([c, wr.zone_name, 20 if wr is PlaceRegion else 17])
	return out


func to_map(p: Vector2) -> Vector2:   # hub-local x/z -> 0..1 across the map image
	return (p - rect.position) / rect.size


# ------------------------------------------------------------------ the minimap

func _build_mini() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	root.offset_left = -16.0 - MINI
	root.offset_right = -16.0
	root.offset_top = 16.0
	root.offset_bottom = 16.0 + MINI
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var tr := TextureRect.new()
	tr.texture = tex
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini_mat = ShaderMaterial.new()
	_mini_mat.shader = load("res://shaders/minimap.gdshader")
	tr.material = _mini_mat
	root.add_child(tr)
	_mini = Control.new()
	_mini.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mini.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini.draw.connect(_draw_mini)
	root.add_child(_mini)


func _draw_mini() -> void:
	var c := Vector2(MINI, MINI) * 0.5
	var r := MINI * 0.5
	var p := Vector2(hub.player.position.x, hub.player.position.z)
	var k := r / MINI_SPAN
	var font := UITheme.title_font()
	for l in _labels:
		var d: Vector2 = (l[0] - p) * k
		if d.length() < r - 20.0:
			var txt := String(l[1])
			var sz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
			_mini.draw_string_outline(font, c + d - Vector2(sz.x * 0.5, -4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.7))
			_mini.draw_string(font, c + d - Vector2(sz.x * 0.5, -4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UITheme.GOLD)
	_draw_quest(_mini, func(q: Vector2) -> Vector2:
		var d := (q - p) * k
		return c + d.limit_length(r - 9.0), 1.0)
	_draw_arrow(_mini, c, hub.player.rotation.y, 9.0)
	# Rim: a gold ring with N at the top
	_mini.draw_arc(c, r - 1.5, 0.0, TAU, 72, Color(0.12, 0.08, 0.05), 5.0, true)
	_mini.draw_arc(c, r - 3.0, 0.0, TAU, 72, UITheme.GOLD_DIM, 2.0, true)
	_mini.draw_string_outline(font, c + Vector2(-5, -r + 17), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.8))
	_mini.draw_string(font, c + Vector2(-5, -r + 17), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UITheme.GOLD)


# ------------------------------------------------------------------ the full map

func _build_full() -> void:
	_full = Control.new()
	_full.set_anchors_preset(Control.PRESET_FULL_RECT)
	_full.mouse_filter = Control.MOUSE_FILTER_STOP
	_full.theme = UITheme.theme()
	_full.visible = false
	add_child(_full)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.02, 0.9)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full.add_child(dim)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UITheme.iron_panel())
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 70
	frame.offset_right = -70
	frame.offset_top = 46
	frame.offset_bottom = -46
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full.add_child(frame)
	_canvas = Control.new()
	_canvas.clip_contents = true
	_canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	_canvas.draw.connect(_draw_full)
	_canvas.gui_input.connect(_on_map_input)
	frame.add_child(_canvas)
	var title := UITheme.title("Map", 30)
	title.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	title.offset_top = 6
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_full.add_child(title)
	var hint := UITheme.title("Mouse wheel zoom  ·  Drag to move  ·  M or Esc close", 15, UITheme.GOLD_DIM)
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.offset_top = -36
	hint.offset_bottom = -12
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_full.add_child(hint)


func toggle() -> void:
	_full.visible = not _full.visible
	hub.map_open = _full.visible
	if _full.visible:
		_zoom = 1.0
		_pan = rect.get_center()
		_canvas.queue_redraw()


## Map pixels per metre at the current zoom (the whole island fits at zoom 1).
func _scale() -> float:
	var sz := _canvas.size
	return minf(sz.x / rect.size.x, sz.y / rect.size.y) * _zoom


func _to_screen(p: Vector2) -> Vector2:
	return _canvas.size * 0.5 + (p - _pan) * _scale()


func _draw_full() -> void:
	var k := _scale()
	_canvas.draw_rect(Rect2(Vector2.ZERO, _canvas.size), SEA_DEEP)
	_canvas.draw_texture_rect(tex, Rect2(_to_screen(rect.position), rect.size * k), false)
	# Roads
	for line in WorldLayout.roads():
		var pts := PackedVector2Array()
		for q in line:
			pts.append(_to_screen(q))
		_canvas.draw_polyline(pts, Color(0.3, 0.2, 0.1, 0.8), maxf(3.0, 5.0 * k), true)
		_canvas.draw_polyline(pts, ROAD, maxf(1.6, 3.0 * k), true)
	var font := UITheme.title_font()
	for l in _labels:
		var txt := String(l[1])
		var fs := int(float(l[2]) * clampf(0.8 + _zoom * 0.25, 1.0, 1.6))
		var sz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var at := _to_screen(l[0]) - Vector2(sz.x * 0.5, -fs * 0.35)
		_canvas.draw_string_outline(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0.08, 0.05, 0.03, 0.85))
		_canvas.draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UITheme.GOLD)
	if hub.prologue != null:   # wayside shrines (WayDecor): a small gold lozenge each
		for q in hub.prologue.shrines:
			var c := _to_screen(q)
			var r := clampf(3.0 + _zoom, 4.0, 8.0)
			var dia := PackedVector2Array([c + Vector2(0, -r * 1.4), c + Vector2(r, 0), c + Vector2(0, r * 1.4), c + Vector2(-r, 0)])
			_canvas.draw_colored_polygon(dia, Color(0.08, 0.05, 0.03, 0.85))
			_canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r), c + Vector2(r * 0.6, 0), c + Vector2(0, r),
				c + Vector2(-r * 0.6, 0)]), UITheme.GOLD)
	_draw_quest(_canvas, func(q: Vector2) -> Vector2: return _to_screen(q), 1.4)
	var p := Vector2(hub.player.position.x, hub.player.position.z)
	_draw_arrow(_canvas, _to_screen(p), hub.player.rotation.y, 12.0)
	# Compass rose in the corner
	var cr := Vector2(_canvas.size.x - 56.0, 64.0)
	_canvas.draw_circle(cr, 30.0, Color(0.08, 0.05, 0.03, 0.6))
	_canvas.draw_colored_polygon(PackedVector2Array([cr + Vector2(0, -26), cr + Vector2(7, 0), cr + Vector2(-7, 0)]), UITheme.GOLD)
	_canvas.draw_colored_polygon(PackedVector2Array([cr + Vector2(0, 26), cr + Vector2(7, 0), cr + Vector2(-7, 0)]), UITheme.GOLD_DIM.darkened(0.4))
	_canvas.draw_string(font, cr + Vector2(-6, -32), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UITheme.GOLD)


func _on_map_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var before := _pan + (mb.position - _canvas.size * 0.5) / _scale()   # (zoom about the cursor)
			_zoom = clampf(_zoom * (1.2 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2), 1.0, 6.0)
			_pan = before - (mb.position - _canvas.size * 0.5) / _scale()
			_clamp_pan()
			_canvas.queue_redraw()
	elif ev is InputEventMouseMotion and _dragging:
		_pan -= (ev as InputEventMouseMotion).relative / _scale()
		_clamp_pan()
		_canvas.queue_redraw()


func _clamp_pan() -> void:
	_pan = _pan.clamp(rect.position, rect.end)


# ------------------------------------------------------------------ shared marks

## The hero: a gold arrowhead pointing the way they face (rotation.y: 0 faces north, -Z).
func _draw_arrow(ci: CanvasItem, at: Vector2, rot_y: float, s: float) -> void:
	var f := Vector2(-sin(rot_y), -cos(rot_y))
	var r := Vector2(-f.y, f.x)
	var pts := PackedVector2Array([at + f * s * 1.3, at - f * s * 0.8 + r * s * 0.85, at - f * s * 0.35, at - f * s * 0.8 - r * s * 0.85])
	ci.draw_colored_polygon(pts, Color(0.1, 0.06, 0.03))
	var inner := PackedVector2Array()
	for q in pts:
		inner.append(at + (q - at) * 0.72)
	ci.draw_colored_polygon(inner, Color(1.0, 0.86, 0.4))


## The quest's goal: a gold ring with a "!" (where QuestLog.target_position() says).
func _draw_quest(ci: CanvasItem, place: Callable, s: float) -> void:
	if hub.quests == null:
		return
	var t := hub.quests.target_position()
	if t == Vector3.INF:
		return
	var at: Vector2 = place.call(Vector2(t.x, t.z))
	var pulse := 1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.006)
	ci.draw_circle(at, 9.0 * s * pulse, Color(0.1, 0.06, 0.03, 0.85))
	ci.draw_arc(at, 9.0 * s * pulse, 0.0, TAU, 32, Color(1.0, 0.82, 0.3), 2.0 * s, true)
	var font := UITheme.title_font()
	var fs := int(15 * s)
	ci.draw_string(font, at + Vector2(-fs * 0.16, fs * 0.36), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.86, 0.4))


# ------------------------------------------------------------------ per frame

func _process(_d: float) -> void:
	if hub == null or hub.player == null:
		return
	var p := Vector2(hub.player.position.x, hub.player.position.z)
	_mini_mat.set_shader_parameter("centre", to_map(p))
	_mini_mat.set_shader_parameter("span", Vector2.ONE * MINI_SPAN / rect.size)
	_mini.get_parent().visible = not _full.visible and not hub.dialog_open
	_mini.queue_redraw()
	if _full.visible:
		_canvas.queue_redraw()


func _unhandled_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	var key := (ev as InputEventKey).physical_keycode
	if key == KEY_M and not hub.dialog_open and not hub.ui_blocked:
		toggle()
		get_viewport().set_input_as_handled()
	elif key == KEY_ESCAPE and _full.visible:
		toggle()
		get_viewport().set_input_as_handled()
