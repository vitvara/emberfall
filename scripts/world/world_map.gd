class_name WorldMap
extends CanvasLayer
## The island's map, painted from the terrain as an old hand-painted parchment map: ochre and olive land
## tinted by each village's biome and shaded by the hills, the sea in grey-blue with an inked coastline,
## ripple lines and wave strokes, woods as a green wash with little inked tree glyphs, rivers inked like
## the coast, roads as worn tracks with dashed ink on top, and every house roof (shaders/map_paint.gdshaderinc
## does the painting from the image built here). Two views of it:
##   the minimap   a round window in the top-right corner, north up, the hero's arrow in the middle and
##                 the quest marker (pinned to the rim when it's out of view); + / − on its rim, the mouse
##                 wheel over it, or = / − with the big map closed zoom it (45..250 m, kept for the session)
##   the full map  M (Esc closes): a framed, burnt-edged parchment sheet over the middle of the screen,
##                 the world still visible (and walkable: the hero keeps moving and the arrow follows)
##                 round it; mouse wheel, = / − or the inked + / − buttons zoom, dragging pans
## Labels: zones in large spaced capitals (the biomes' lands, other zones), villages with an inked castle,
## and smaller points of interest with their own icons once zoomed in (lookouts, shrines, bridges, fords,
## huts, inns, towers, the named villagers).
## All positions are hub-local x/z.

const RES := 2.0                 # metres per map pixel (one terrain vertex)
const WOOD := 8.0                # metres per woodland texel
const MINI := 190.0              # minimap diameter (px)
const MINI_MIN := 45.0           # minimap zoom range: metres from its centre to the rim
const MINI_MAX := 250.0
const ZOOM_MAX := 16.0
const INK := Color(0.21, 0.13, 0.07)
const PAPER := Color(0.9, 0.83, 0.66)
const GILT := Color(0.74, 0.6, 0.33)
const OCHRE := Color(0.84, 0.72, 0.48)
const ROCK := Color(0.62, 0.56, 0.47)
const SNOW := Color(0.9, 0.87, 0.78)
const ROAD := Color(0.46, 0.32, 0.18)
const ROOF := Color(0.5, 0.3, 0.22)
const SEA_PAINT := Color(0.86, 0.78, 0.58)   # (the RGB under the sea: the shader paints the water itself)
const BIOME_TINT := {"meadow": Color(0.78, 0.73, 0.42), "hills": Color(0.6, 0.68, 0.4), "autumn": Color(0.85, 0.63, 0.36),
	"mystic": Color(0.54, 0.64, 0.52), "highland": Color(0.68, 0.63, 0.52)}
const LAND_NAMES := {"meadow": "The Meadows", "hills": "The Green Hills", "autumn": "The Golden Woods",
	"mystic": "The Dreaming Wood"}
const TITLE := "The Prologue Isle"

static var mini_span := 95.0     # metres from the minimap's centre to its rim (kept for the session)

var hub: HubWorld
var rect := Rect2()              # the hub-local area the map image covers
var tex: ImageTexture
var wood_tex: ImageTexture
var _code := PackedByteArray()   # the height code (A) per map pixel: finding open sea for the ship
var _mw := 0
var _mh := 0
var _mini: Control
var _mini_mat: ShaderMaterial
var _full: Control               # full-screen root: ignores the mouse, so the world round the sheet stays live
var _sheet: Control              # the parchment: takes the mouse (drag, wheel), never the keyboard
var _paper: ColorRect
var _paper_mat: ShaderMaterial
var _ink: Control                # roads, mountains, icons, names (redrawn when the view changes)
var _live: Control               # the hero's arrow and the quest marker (every frame)
var _deco: Control               # frame, compass rose, title banner
var _zoom := 1.0
var _ink_hero := Vector2.INF     # where the hero was when the names were last placed (they move aside as it walks)
var _pan := Vector2.ZERO         # hub-local x/z at the view's centre
var _dragging := false
var _lands: Array = []           # [Vector2, name]: large spaced capitals
var _villages: Array = []        # [Vector2, name]
var _peaks: Array = []           # [Vector2 centre, radius m]
var _roads: Array = []           # [PackedVector2Array (thinned), main road?]
var _sea_marks: Array = []       # [Vector2, "ship" | "serpent"] (found on first opening)
var _sea_done := false


func setup(world: HubWorld) -> void:
	hub = world
	layer = 5
	_paint()
	_gather()
	_build_mini()
	_build_full()
	# The quest tracker moves down out of the minimap's way
	if hub.quests != null and hub.quests._tracker != null:
		hub.quests._tracker.offset_top = 16.0 + MINI + 22.0
	var args := OS.get_cmdline_user_args()
	if "--map" in args:   # (dev: open the full map, e.g. for a screenshot; --map-zoom=<z>, --map-walk)
		get_tree().create_timer(2.0).timeout.connect(func():
			toggle()
			for a in args:
				if String(a).begins_with("--map-zoom="):
					_zoom = clampf(float(String(a).get_slice("=", 1)), 1.0, ZOOM_MAX)
					_pan = Vector2(hub.player.position.x, hub.player.position.z)
					_clamp_pan()
					_view_changed()
			if "--map-walk" in args:   # (hold W for 2.5 s with the map open: the hero walks, the arrow follows)
				var p0 := hub.player.position
				_dev_key(KEY_W, true)
				get_tree().create_timer(2.5).timeout.connect(func():
					_dev_key(KEY_W, false)
					print("[map] walked with the map open: %.1f m (map open: %s)" % [p0.distance_to(hub.player.position), hub.map_open])))


static func _dev_key(k: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.keycode = k
	ev.pressed = down
	Input.parse_input_event(ev)


# ------------------------------------------------------------------ painting the map image

func _paint() -> void:
	var t: WorldTerrain = hub.terrain
	var full := t._map_rect
	# Crop to the island and a band of sea round it (the lava and the Outpost north of it stay off the map)
	var hg := t._hgt   # (locals: member and constant lookups per pixel are what make this loop slow)
	var cov := t._cover
	var mw := t._map_w
	var mh := t._map_h
	var sea_y := WorldLayout.SEA_Y
	var land_z := WorldLayout.LAND_Z - 8.0
	var sp := WorldTerrain.SPACING
	var gx0 := mw
	var gx1 := -1
	var gz0 := mh
	var gz1 := -1
	for gz in mh:
		if full.position.y + gz * sp < land_z:
			continue
		var row := gz * mw
		for gx in mw:
			if hg[row + gx] >= sea_y:
				gx0 = mini(gx0, gx)
				gx1 = maxi(gx1, gx)
				gz0 = mini(gz0, gz)
				gz1 = maxi(gz1, gz)
	var land := Rect2(full.position + Vector2(gx0, gz0) * sp, Vector2(gx1 - gx0, gz1 - gz0) * sp)
	rect = land.grow(70.0).intersection(full)
	rect.position.y = maxf(rect.position.y, WorldLayout.LAND_Z - 40.0)
	rect.size.y = minf(rect.size.y, full.end.y - rect.position.y)
	var w := int(rect.size.x / RES)
	var h := int(rect.size.y / RES)
	_mw = w
	_mh = h
	var ox := int((rect.position.x - full.position.x) / WorldTerrain.SPACING)
	var oz := int((rect.position.y - full.position.y) / WorldTerrain.SPACING)
	var L: Dictionary = hub.prologue.layout if hub.prologue != null else {}
	# Marks painted into the land: 1 river, 2 road, 3 roof
	var mark := PackedByteArray()
	mark.resize(w * h)
	for r in L.get("rivers", []):
		var pts: PackedVector2Array = r["pts"]
		var last := Vector2.INF
		for k in pts.size():
			var hw := float(r["hw"][k])
			if k > 0 and k < pts.size() - 1 and pts[k].distance_to(last) < maxf(hw * 0.5, RES):
				continue
			last = pts[k]
			_stamp(mark, w, h, (pts[k] - rect.position) / RES, maxf(hw, 1.5) / RES, 1)
	for road in L.get("roads", []):
		var pts: PackedVector2Array = road["pts"]
		var rr := maxf(float(road["hw"]) * 0.6, 1.2) / RES
		for k in pts.size():
			_stamp(mark, w, h, (pts[k] - rect.position) / RES, rr, 2)
	for v in L.get("villages", []):
		for b in v["buildings"]:
			_roof(mark, w, h, b)
	for b in L.get("huts", []):
		_roof(mark, w, h, b)
	# Biome tint per woodland cell (from the villages' biomes, as the generator spreads them)
	var ww := int(ceilf(rect.size.x / WOOD))
	var wh := int(ceilf(rect.size.y / WOOD))
	var tint: Array = []
	tint.resize(ww * wh)
	var vs: Array = L.get("villages", [])
	for cz in wh:
		for cx in ww:
			var q := rect.position + Vector2(cx + 0.5, cz + 0.5) * WOOD
			var acc := Color(0, 0, 0)
			var sw := 0.0
			for v in vs:
				var wt := exp(-q.distance_to(v["centre"]) / 260.0)
				acc += BIOME_TINT.get(String(v.get("biome", "meadow")), BIOME_TINT["meadow"]) * wt
				sw += wt
			tint[cz * ww + cx] = acc / sw if sw > 0.0 else BIOME_TINT["meadow"]
	var data := PackedByteArray()
	data.resize(w * h * 4)
	_code.resize(w * h)
	var light := Vector3(-0.55, 0.62, -0.55).normalized()   # (from the north-west, as maps are lit)
	var cell_k := RES / WOOD
	for py in h:
		var gz := mini(oz + py, mh - 1)
		var z := rect.position.y + py * RES
		var trow := mini(int(py * cell_k), wh - 1) * ww
		for px in w:
			var gx := mini(ox + px, mw - 1)
			var i := gz * mw + gx
			var e := hg[i]
			var mk := mark[py * w + px]
			var c := SEA_PAINT
			var a := 0.0
			if z >= land_z:   # (the map shows the lava as open sea)
				a = clampf(0.5 + (e - sea_y) / (40.0 if e > sea_y else 24.0), 0.0, 1.0)
			if a >= 0.5 or mk == 1:
				var ex := hg[i + 1] if gx < mw - 1 else e
				var ez := hg[i + mw] if gz < mh - 1 else e
				var n := Vector3(e - ex, sp, e - ez).normalized()
				var shade := clampf(0.86 + (n.dot(light) - light.y) * 1.3, 0.62, 1.12)
				var slope := 1.0 - n.y
				var tc: Color = tint[trow + mini(int(px * cell_k), ww - 1)]
				c = OCHRE.lerp(tc, clampf(cov[i], 0.0, 1.0) * 0.85)
				if e > 50.0:
					c = c.lerp(BIOME_TINT["highland"], smoothstep(50.0, 110.0, e))
				if slope > 0.12:
					c = c.lerp(ROCK, smoothstep(0.12, 0.32, slope))
				if e > 135.0:
					c = c.lerp(SNOW, smoothstep(135.0, 165.0, e))
				c = c * shade
				if mk == 2:
					c = c.lerp(ROAD, 0.32)
				elif mk == 3:
					c = ROOF * clampf(shade, 0.85, 1.1)
				elif mk == 1:
					a = 0.47
			var j := (py * w + px) * 4
			data[j] = clampi(int(c.r * 255.0), 0, 255)
			data[j + 1] = clampi(int(c.g * 255.0), 0, 255)
			data[j + 2] = clampi(int(c.b * 255.0), 0, 255)
			var ab := clampi(int(a * 255.0), 0, 255)
			data[j + 3] = ab
			_code[py * w + px] = ab
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps()
	tex = ImageTexture.create_from_image(img)
	_paint_woods(ww, wh, L)


## The woods: tree density and kind per WOOD-metre cell (R density, G pines, B autumn/dead, A mystic).
func _paint_woods(ww: int, wh: int, L: Dictionary) -> void:
	var cnt := PackedFloat32Array()
	cnt.resize(ww * wh)
	var kinds := PackedVector3Array()
	kinds.resize(ww * wh)
	var trees: Array = L.get("trees", [])
	var from_layout := not trees.is_empty()
	if not from_layout:
		trees = hub.all_trees
	for e in trees:
		var q: Vector2
		var nm: String
		var biome := ""
		if from_layout:
			var p: Vector3 = e[1]
			q = Vector2(p.x, p.z)
			nm = String(e[0])
			biome = String(e[4])
		else:
			q = e[0]
			nm = String(e[2])
		var c := ((q - rect.position) / WOOD).floor()
		if c.x < 0 or c.y < 0 or c.x >= ww or c.y >= wh:
			continue
		var k := int(c.y) * ww + int(c.x)
		cnt[k] += 1.0
		kinds[k] += Vector3(1.0 if nm.contains("pine") else 0.0,
			1.0 if biome == "autumn" or nm.contains("dead") else 0.0, 1.0 if biome == "mystic" else 0.0)
	var data := PackedByteArray()
	data.resize(ww * wh * 4)
	for cz in wh:
		for cx in ww:
			var k := cz * ww + cx
			var n := maxf(cnt[k], 1.0)
			var j := k * 4
			data[j] = clampi(int(cnt[k] / 2.2 * 255.0), 0, 255)
			data[j + 1] = clampi(int(kinds[k].x / n * 255.0), 0, 255)
			data[j + 2] = clampi(int(kinds[k].y / n * 255.0), 0, 255)
			data[j + 3] = clampi(int(kinds[k].z / n * 255.0), 0, 255)
	wood_tex = ImageTexture.create_from_image(Image.create_from_data(ww, wh, false, Image.FORMAT_RGBA8, data))
	# The lands' names: at the middle of each biome's woods
	if from_layout:
		var sums := {}
		for e in trees:
			var b := String(e[4])
			if not LAND_NAMES.has(b):
				continue
			var p: Vector3 = e[1]
			if not sums.has(b):
				sums[b] = [Vector2.ZERO, 0, []]
			sums[b][0] += Vector2(p.x, p.z)
			sums[b][1] += 1
			if int(sums[b][1]) % 23 == 0:
				sums[b][2].append(Vector2(p.x, p.z))
		var avoid: Array = []
		for v in L.get("villages", []):
			avoid.append(v["centre"])
		for m in L.get("mountains", []):
			avoid.append(m["c"])
		for b in sums:
			if int(sums[b][1]) < 150:
				continue
			var mid: Vector2 = sums[b][0] / float(sums[b][1])
			var best := mid
			var bs := -INF
			for q in sums[b][2]:
				var clear := INF
				for a in avoid:
					clear = minf(clear, maxf(absf(q.y - a.y), absf(q.x - a.x) * 0.3))   # (names run wide, not tall)
				var sc: float = minf(clear, 330.0) - q.distance_to(mid) * 0.25
				if sc > bs:
					bs = sc
					best = q
			_lands.append([best, String(LAND_NAMES[b])])
			avoid.append(best)


static func _stamp(mark: PackedByteArray, w: int, h: int, c: Vector2, r: float, v: int) -> void:
	var r2 := r * r
	for y in range(maxi(0, int(c.y - r)), mini(h - 1, int(c.y + r)) + 1):
		for x in range(maxi(0, int(c.x - r)), mini(w - 1, int(c.x + r)) + 1):
			if (x - c.x) * (x - c.x) + (y - c.y) * (y - c.y) <= r2:
				var i := y * w + x
				if v == 1 or mark[i] == 0:
					mark[i] = v


## A building's footprint as roof pixels (its yaw turns local x/z like a Node3D's rotation.y).
func _roof(mark: PackedByteArray, w: int, h: int, b: Dictionary) -> void:
	if String(b.get("kind", "")) == "well":
		return
	var at: Vector2 = b["at"]
	var yaw := float(b.get("yaw", 0.0))
	var ax := Vector2(cos(yaw), -sin(yaw))
	var az := Vector2(sin(yaw), cos(yaw))
	var hx := float(b.get("w", 6.0)) * 0.5
	var hz := float(b.get("d", 6.0)) * 0.5
	var c := (at - rect.position) / RES
	var rr := Vector2(hx, hz).length() / RES
	for y in range(maxi(0, int(c.y - rr)), mini(h - 1, int(c.y + rr)) + 1):
		for x in range(maxi(0, int(c.x - rr)), mini(w - 1, int(c.x + rr)) + 1):
			var d := (Vector2(x, y) - c) * RES
			if absf(d.dot(ax)) <= hx and absf(d.dot(az)) <= hz:
				mark[y * w + x] = 3


## The names and marks that don't move: villages, the lands, peaks, roads (thinned for drawing).
func _gather() -> void:
	var L: Dictionary = hub.prologue.layout if hub.prologue != null else {}
	for v in L.get("villages", []):
		_villages.append([v["centre"], String(v["name"])])
	for m in L.get("mountains", []):
		_peaks.append([m["c"], float(m["r"])])
	for road in L.get("roads", []):
		var pts: PackedVector2Array = road["pts"]
		var kind := String(road["kind"])
		var thin := PackedVector2Array()
		for k in pts.size():
			if k == 0 or k == pts.size() - 1 or pts[k].distance_to(thin[thin.size() - 1]) >= 5.0:
				thin.append(pts[k])
		_roads.append([thin, kind == "trunk" or kind == "trail"])
	for line in WorldLayout.roads():
		_roads.append([PackedVector2Array(line), true])
	for r in hub.regions:
		var wr := r as WorldRegion
		if wr.zone_name == "":
			continue
		var c := Vector2(wr.position.x, wr.position.z)
		if wr is PlaceRegion:
			_villages.append([c, wr.zone_name])
		elif not wr is FarmRegion:
			_lands.append([c, wr.zone_name])


## Points of interest, gathered when drawn (shrines and villagers appear as their villages are built):
## [Vector2, name, icon, the zoom they show from].
func _pois() -> Array:
	var out: Array = []
	for r in hub.regions:
		if r is FarmRegion and (r as WorldRegion).zone_name != "":
			out.append([Vector2(r.position.x, r.position.z), (r as WorldRegion).zone_name, "farm", 1.0])
	if hub.prologue == null:
		return out
	var L: Dictionary = hub.prologue.layout
	for lk in L.get("lookouts", []):
		out.append([lk["at"], "The Lookout", "cairn", 1.4])
	for q in hub.prologue.shrines:
		out.append([q, "Wayside Shrine", "shrine", 2.2])
	for br in L.get("bridges", []):
		out.append([(br["a"] + br["b"]) * 0.5, "Stone Bridge" if String(br.get("kind", "")) == "trunk" else "Bridge", "bridge", 2.0])
	for f in L.get("fords", []):
		out.append([f["at"], "Ford", "ford", 2.6])
	for b in L.get("huts", []):
		out.append([b["at"], "Hut", "hut", 2.6])
	for v in L.get("villages", []):
		for b in v["buildings"]:
			var k := String(b["kind"])
			if k == "inn":
				out.append([b["at"], "Inn", "inn", 3.4])
			elif k == "tower":
				out.append([b["at"], "Watchtower", "tower", 3.4])
			elif k == "well":
				out.append([b["at"], "Well", "well", 4.4])
	return out   # (no villagers on the map: user, 2026-12-02)


func to_map(p: Vector2) -> Vector2:   # hub-local x/z -> 0..1 across the map image
	return (p - rect.position) / rect.size


# ------------------------------------------------------------------ the minimap

class _Round extends Control:
	func _has_point(p: Vector2) -> bool:
		return p.distance_to(size * 0.5) <= size.x * 0.5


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
	_mini_mat.set_shader_parameter("map_tex", tex)
	_mini_mat.set_shader_parameter("wood_tex", wood_tex)
	_mini_mat.set_shader_parameter("map_size_m", rect.size)
	tr.material = _mini_mat
	root.add_child(tr)
	_mini = _Round.new()   # (the wheel over the round map zooms it; clicks pass on to the world)
	_mini.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mini.mouse_filter = Control.MOUSE_FILTER_PASS
	_mini.draw.connect(_draw_mini)
	_mini.gui_input.connect(func(ev: InputEvent):
		var mb := ev as InputEventMouseButton
		if mb != null and mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_mini_zoom(1.0 / 1.15 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.15)
			_mini.accept_event())
	root.add_child(_mini)
	for k in 2:
		var b := _ink_button("−" if k == 0 else "+", 20.0, 15)
		b.position = Vector2(MINI * 0.5 + (-46.0 if k == 0 else 26.0), MINI - 26.0)
		b.pressed.connect(_mini_zoom.bind(1.3 if k == 0 else 1.0 / 1.3))
		root.add_child(b)


func _mini_zoom(f: float) -> void:
	mini_span = clampf(mini_span * f, MINI_MIN, MINI_MAX)


## A small inked button on parchment that never takes the keyboard focus.
func _ink_button(txt: String, sz: float, fs: int) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.size = Vector2(sz, sz)
	b.custom_minimum_size = Vector2(sz, sz)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.add_theme_font_override("font", UITheme.title_font())
	b.add_theme_font_size_override("font_size", fs)
	for st in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = PAPER.darkened(0.12 if st == "pressed" else 0.0).lightened(0.06 if st == "hover" else 0.0)
		sb.border_color = INK
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(3)
		sb.content_margin_top = -2.0
		b.add_theme_stylebox_override(st, sb)
	for cn in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(cn, INK)
	return b


func _draw_mini() -> void:
	var c := Vector2(MINI, MINI) * 0.5
	var r := MINI * 0.5
	var p := Vector2(hub.player.position.x, hub.player.position.z)
	var k := r / mini_span
	var font := UITheme.body_font()
	if mini_span <= 130.0:
		for poi in _pois():
			if float(poi[3]) > 3.0:
				continue
			var d: Vector2 = (poi[0] - p) * k
			if d.length() < r - 14.0:
				_icon(_mini, String(poi[2]), c + d, 0.7)
	for l in _villages:
		var d: Vector2 = (l[0] - p) * k
		if d.length() < r - 20.0:
			_icon(_mini, "castle", c + d, 0.6)
			_text(_mini, font, c + d + Vector2(0, 18), String(l[1]), 14, INK)
	for a in _hunt():   # (the kill step's monster areas, when they fit inside the rim)
		var d: Vector2 = (a["c"] - p) * k
		if d.length() + float(a["r"]) * k < r - 6.0:
			_draw_area(_mini, c + d, float(a["r"]) * k, String(a["name"]), 0.8)
	_draw_quest(_mini, func(q: Vector2) -> Vector2:
		var d := (q - p) * k
		return c + d.limit_length(r - 9.0), 1.0)
	_draw_arrow(_mini, c, hub.player.rotation.y, 9.0)
	# Rim: a dark ring and a worn gilt line, N at the top
	_mini.draw_arc(c, r - 1.5, 0.0, TAU, 72, Color(0.12, 0.08, 0.05), 5.0, true)
	_mini.draw_arc(c, r - 3.5, 0.0, TAU, 72, GILT, 2.0, true)
	var tf := UITheme.title_font()
	_mini.draw_string_outline(tf, c + Vector2(-5, -r + 18), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, PAPER * Color(1, 1, 1, 0.7))
	_mini.draw_string(tf, c + Vector2(-5, -r + 18), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, INK)


# ------------------------------------------------------------------ the full map

func _build_full() -> void:
	_full = Control.new()
	_full.set_anchors_preset(Control.PRESET_FULL_RECT)
	_full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full.visible = false
	add_child(_full)
	var dim := ColorRect.new()   # (a light dim: the world stays visible and walkable round the sheet)
	dim.color = Color(0.02, 0.015, 0.01, 0.22)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full.add_child(dim)
	_sheet = Control.new()
	_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	_sheet.focus_mode = Control.FOCUS_NONE
	_sheet.gui_input.connect(_on_map_input)
	_full.add_child(_sheet)
	_paper = ColorRect.new()
	_paper.set_anchors_preset(Control.PRESET_FULL_RECT)
	_paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_paper_mat = ShaderMaterial.new()
	_paper_mat.shader = load("res://shaders/world_map.gdshader")
	_paper_mat.set_shader_parameter("map_tex", tex)
	_paper_mat.set_shader_parameter("wood_tex", wood_tex)
	_paper_mat.set_shader_parameter("map_size_m", rect.size)
	_paper.material = _paper_mat
	_sheet.add_child(_paper)
	_ink = Control.new()
	_ink.clip_contents = true
	_ink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ink.draw.connect(_draw_ink)
	_sheet.add_child(_ink)
	_live = Control.new()
	_live.clip_contents = true
	_live.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_live.draw.connect(_draw_live)
	_sheet.add_child(_live)
	_deco = Control.new()
	_deco.set_anchors_preset(Control.PRESET_FULL_RECT)
	_deco.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deco.draw.connect(_draw_deco)
	_sheet.add_child(_deco)
	for k in 2:
		var b := _ink_button("+" if k == 0 else "−", 30.0, 20)
		b.name = "ZoomIn" if k == 0 else "ZoomOut"
		b.pressed.connect(_zoom_by.bind(1.25 if k == 0 else 0.8, Vector2.INF))
		_sheet.add_child(b)
	get_viewport().size_changed.connect(_layout)
	_layout()


## The sheet: ~78% of the screen's height, a little wider than tall, centred.
func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	var h := roundf(vs.y * 0.72)
	var w := minf(roundf(h * 1.22), vs.x - 40.0)
	_sheet.position = Vector2(roundf((vs.x - w) * 0.5), roundf(vs.y * 0.11))
	_sheet.size = Vector2(w, h)
	_ink.position = Vector2(24, 24)
	_ink.size = Vector2(w, h) - Vector2(48, 48)
	_live.position = _ink.position
	_live.size = _ink.size
	_sheet.get_node("ZoomIn").position = Vector2(w - 78, h - 126)
	_sheet.get_node("ZoomOut").position = Vector2(w - 78, h - 90)
	_paper_mat.set_shader_parameter("sheet_px", Vector2(w, h))
	_sea_done = false
	_view_changed()


func toggle() -> void:
	_full.visible = not _full.visible
	hub.map_open = _full.visible
	if _full.visible:
		_zoom = 1.0
		_pan = rect.get_center()
		_dragging = false
		_view_changed()


## The map's view area inside the sheet (sheet pixels): clear of the banner and the frame.
func _view() -> Rect2:
	return Rect2(Vector2(44, 70), _sheet.size - Vector2(88, 124))


## Map pixels per metre at the current zoom (the whole island fits at zoom 1).
func _scale() -> float:
	var v := _view().size
	return minf(v.x / rect.size.x, v.y / rect.size.y) * _zoom


func _to_screen(p: Vector2) -> Vector2:   # hub-local -> sheet pixels
	return _view().get_center() + (p - _pan) * _scale()


func _view_changed() -> void:
	if _sheet == null:
		return
	var k := _scale()
	var o := _pan - _view().get_center() / k   # (hub-local at the sheet's top-left)
	_paper_mat.set_shader_parameter("uv_origin", (o - rect.position) / rect.size)
	_paper_mat.set_shader_parameter("uv_per_px", Vector2.ONE / k / rect.size)
	_ink.queue_redraw()
	_live.queue_redraw()
	_deco.queue_redraw()


func _zoom_by(f: float, about: Vector2) -> void:
	if about == Vector2.INF:
		about = _view().get_center()
	var before := _pan + (about - _view().get_center()) / _scale()   # (zoom about the cursor)
	_zoom = clampf(_zoom * f, 1.0, ZOOM_MAX)
	_pan = before - (about - _view().get_center()) / _scale()
	_clamp_pan()
	_view_changed()


func _on_map_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_zoom_by(1.2 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2, mb.position)
		_sheet.accept_event()   # (no click on the map reaches the world: no attacks, no targeting)
	elif ev is InputEventMouseMotion and _dragging:
		_pan -= (ev as InputEventMouseMotion).relative / _scale()
		_clamp_pan()
		_view_changed()
		_sheet.accept_event()


func _clamp_pan() -> void:
	_pan = _pan.clamp(rect.position, rect.end)


# ------------------------------------------------------------------ drawing the full map

const ICON_INK_W := 1.3


## Everything inked that only moves with the view.
func _draw_ink() -> void:
	var off := _ink.position   # (sheet -> this control)
	var k := _scale()
	var vr := Rect2(Vector2(-60, -60), _ink.size + Vector2(120, 120))
	# Roads: dashed ink on the painted tracks; the village streets once zoomed in
	for rd in _roads:
		var main: bool = rd[1]
		if not main and _zoom < 2.4:
			continue
		var pts: PackedVector2Array = rd[0]
		var sp := PackedVector2Array()
		for q in pts:
			sp.append(_to_screen(q) - off)
		_dashes(_ink, sp, 6.0 if main else 3.0, 4.0 if main else 3.0, Color(INK, 0.75 if main else 0.5), 1.4 if main else 1.0)
	# Mountains: inked peaks (fading as the painted relief takes over close up)
	var ma := clampf(1.0 - (_zoom - 2.0) / 1.5, 0.0, 1.0)
	if ma > 0.0:
		for pk in _peaks:
			var c := _to_screen(pk[0]) - off
			if vr.has_point(c):
				_mountain(_ink, c, clampf(float(pk[1]) * k * 0.55, 16.0, 46.0) * (0.8 + 0.2 * _zoom), ma)
	_find_sea_marks()
	for sm in _sea_marks:
		var c := _to_screen(sm[0]) - off
		if vr.has_point(c):
			if sm[1] == "ship":
				_ship(_ink, c, clampf(0.8 + 0.2 * _zoom, 1.0, 1.6))
			else:
				_serpent(_ink, c, clampf(0.8 + 0.2 * _zoom, 1.0, 1.6))
	var body := UITheme.body_font()
	var title := UITheme.title_font()
	# The lands: large spaced capitals (they fade as the view closes in)
	var la := clampf(1.0 - (_zoom - 2.2) / 1.2, 0.0, 1.0)
	if la > 0.0:
		for l in _lands:
			var txt := String(l[1]).to_upper()
			var at_m := _land_label_at(l[0], _spaced_width(title, txt, 17, 4.0) / k, 17.0 / k)
			_spaced(_ink, title, _to_screen(at_m) - off, txt, 17, 4.0, Color(INK, 0.6 * la))
	# Points of interest, then the villages over them
	var pa := []
	for poi in _pois():
		if _zoom >= float(poi[3]):
			var c := _to_screen(poi[0]) - off
			if vr.has_point(c):
				pa.append([c, poi])
	for e in pa:
		_icon(_ink, String(e[1][2]), e[0], clampf(0.8 + 0.1 * _zoom, 0.9, 1.3))
	var taken: Array = []   # (a name that would overlap one already written is left out)
	# the hero's arrow and the quest marker are drawn over the ink: keep names out from under them
	_ink_hero = Vector2(hub.player.position.x, hub.player.position.z) if hub.player != null else Vector2.INF
	for m in _marker_spots():
		taken.append(Rect2(_to_screen(m) - off - Vector2(22, 22), Vector2(44, 44)))
	for e in pa:
		var fs := 13 if String(e[1][2]) != "npc" else 12
		var tw := body.get_string_size(String(e[1][1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var placed := false
		for dir in [Vector2(0, 18), Vector2(0, -18), Vector2(tw * 0.5 + 16, 2), Vector2(-tw * 0.5 - 16, 2)]:   # (below, above, right, left)
			var at: Vector2 = e[0] + dir
			var box := Rect2(at - Vector2(tw * 0.5 + 2, fs * 0.7), Vector2(tw + 4, fs * 1.2))
			if taken.any(func(o: Rect2) -> bool: return o.intersects(box)):
				continue
			taken.append(box)
			_text(_ink, body, at, String(e[1][1]), fs, INK)
			placed = true
			break
		if not placed:
			continue
	var close := _zoom >= 3.4
	for v in _villages:
		var c := _to_screen(v[0]) - off
		if not vr.has_point(c):
			continue
		var s := clampf(0.85 + 0.12 * _zoom, 1.0, 1.4)
		if not close:
			_icon(_ink, "castle", c, s)
			_text(_ink, body, c + Vector2(0, 28 * s), String(v[1]), int(21 * s), INK)
		else:   # (close in, the houses show: the name sits above them)
			_text(_ink, body, c + Vector2(0, -60.0 * _zoom * 0.25), String(v[1]), int(24 * s), INK)


## The hero's and the quest marker's hub-local spots (names are written clear of them).
func _marker_spots() -> Array:
	var out: Array = []
	if hub.player != null:
		out.append(Vector2(hub.player.position.x, hub.player.position.z))
	if hub.quests != null:
		var t := hub.quests.target_position()
		if t != Vector3.INF:
			out.append(Vector2(t.x, t.z))
	return out


## The hero and the quest (every frame: the hero keeps walking with the map open).
func _draw_live() -> void:
	var off := _live.position
	for a in _hunt():
		_draw_area(_live, _to_screen(a["c"]) - off, float(a["r"]) * _scale(), String(a["name"]), 1.1)
	_draw_quest(_live, func(q: Vector2) -> Vector2: return _to_screen(q) - off, 1.3)
	var p := Vector2(hub.player.position.x, hub.player.position.z)
	_draw_arrow(_live, _to_screen(p) - off, hub.player.rotation.y, 12.0)


## The frame, the compass rose and the title ribbon (fixed on the sheet).
func _draw_deco() -> void:
	var sz := _sheet.size
	# Neatline: a worn gilt rule and a fine ink one inside it, gilt corner pieces
	var r1 := Rect2(Vector2(30, 30), sz - Vector2(60, 60))
	var r2 := r1.grow(-6)
	_deco.draw_rect(r1, Color(GILT, 0.8), false, 2.5)
	_deco.draw_rect(r2, Color(INK, 0.7), false, 1.0)
	for cn in [r1.position, Vector2(r1.end.x, r1.position.y), r1.end, Vector2(r1.position.x, r1.end.y)]:
		var dx := 1.0 if cn.x < sz.x * 0.5 else -1.0
		var dy := 1.0 if cn.y < sz.y * 0.5 else -1.0
		var c: Vector2 = cn
		var dia := PackedVector2Array([c + Vector2(0, -9), c + Vector2(9, 0), c + Vector2(0, 9), c + Vector2(-9, 0)])
		_deco.draw_colored_polygon(dia, GILT)
		_deco.draw_polyline(_closed(dia), INK, 1.2, true)
		_deco.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -4), c + Vector2(4, 0), c + Vector2(0, 4), c + Vector2(-4, 0)]), INK)
		for f in [Vector2(dx, 0), Vector2(0, dy)]:   # (a little scrolled flourish along each rule)
			var pts := PackedVector2Array()
			for i in 9:
				var tt := i / 8.0
				pts.append(c + f * (12.0 + 26.0 * tt) + Vector2(f.y, f.x) * Vector2(dx, dy) * sin(tt * PI) * 5.0)
			_deco.draw_polyline(pts, Color(GILT, 0.9), 1.6, true)
	_compass(_deco, Vector2(sz.x - 96, 118), 40.0)
	var hint := "Wheel or + / −  zoom   ·   drag to move   ·   M or Esc to close"
	_text(_deco, UITheme.body_font(), Vector2(sz.x * 0.5, sz.y - 46), hint, 14, Color(INK, 0.8))
	_banner(_deco, Vector2(sz.x * 0.5, 30), TITLE if hub.prologue != null else "Emberfall")


func _closed(p: PackedVector2Array) -> PackedVector2Array:
	var o := p.duplicate()
	o.append(p[0])
	return o


## Dashed line along a screen-space polyline.
func _dashes(ci: CanvasItem, pts: PackedVector2Array, on: float, off: float, col: Color, w: float) -> void:
	var segs := PackedVector2Array()
	var t := 0.0
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var l := a.distance_to(b)
		if l < 0.01:
			continue
		var d := (b - a) / l
		var s := 0.0
		while s < l:
			var ph := fmod(t, on + off)
			var step := minf((on - ph) if ph < on else (on + off - ph), l - s)
			if ph < on:
				segs.append(a + d * s)
				segs.append(a + d * (s + step))
			s += step
			t += step
	if segs.size() >= 2:
		ci.draw_multiline(segs, col, w, true)


## Ink text centred on `at` (the baseline a little below), with a faint paper halo for legibility.
func _text(ci: CanvasItem, font: Font, at: Vector2, txt: String, fs: int, col: Color) -> void:
	var sz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var p := at - Vector2(sz.x * 0.5, -fs * 0.32)
	ci.draw_string_outline(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(PAPER, 0.55 * col.a))
	ci.draw_string(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _spaced_width(font: Font, txt: String, fs: int, gap: float) -> float:
	var total := -gap
	for ch in txt:
		total += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + gap
	return total


## Where a zone name sits so the whole word (w metres wide, h tall) stays on land and clear of the villages:
## the given centre, else the nearest sideways (then up/down) slide that fits; the centre if none does.
func _land_label_at(c: Vector2, w: float, h: float) -> Vector2:
	var best := c
	var best_cost := INF
	for dz in [0.0, -40.0, 40.0, -80.0, 80.0]:
		for dx in range(-400, 401, 20):
			var q := c + Vector2(dx, dz)
			var cost := absf(dx) + absf(dz) * 1.5
			if cost >= best_cost:
				continue
			var ok := true
			for i in 9:   # (the word's span, and a line above and below it)
				var px := q.x + (i / 8.0 - 0.5) * w
				for oz in [-h * 0.6, 0.0, h * 0.6]:
					var cell := ((Vector2(px, q.y + oz) - rect.position) / RES).floor()
					if cell.x < 0 or cell.y < 0 or cell.x >= _mw or cell.y >= _mh or _code[int(cell.y) * _mw + int(cell.x)] <= 90:
						ok = false
			for v in _villages:
				if absf(v[0].x - q.x) < w * 0.5 + 45.0 and absf(v[0].y - q.y) < h + 45.0:
					ok = false
			if ok:
				best = q
				best_cost = cost
	return best


## Large capitals with wide letter spacing, centred on `at`.
func _spaced(ci: CanvasItem, font: Font, at: Vector2, txt: String, fs: int, gap: float, col: Color) -> void:
	var widths: Array = []
	var total := 0.0
	for ch in txt:
		var cw := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + gap
		widths.append(cw)
		total += cw
	var x := at.x - (total - gap) * 0.5
	for i in txt.length():
		var p := Vector2(x, at.y + fs * 0.35)
		ci.draw_string_outline(font, p, txt[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(PAPER, 0.4 * col.a))
		ci.draw_string(font, p, txt[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		x += widths[i]


func _shape(ci: CanvasItem, pts: PackedVector2Array, fill: Color, w := ICON_INK_W) -> void:
	ci.draw_colored_polygon(pts, fill)
	ci.draw_polyline(_closed(pts), INK, w, true)


## A rectangle with a crenellated top (screen points, clockwise from the bottom-left).
static func _crenel(x0: float, y0: float, x1: float, y1: float, n: int, dh: float) -> PackedVector2Array:
	var pts := PackedVector2Array([Vector2(x0, y1)])
	var seg := (x1 - x0) / float(2 * n - 1)
	for i in 2 * n - 1:
		var y := y0 if i % 2 == 0 else y0 + dh
		pts.append(Vector2(x0 + i * seg, y))
		pts.append(Vector2(x0 + (i + 1) * seg, y))
	pts.append(Vector2(x1, y1))
	return pts


func _at(pts: PackedVector2Array, at: Vector2, s: float) -> PackedVector2Array:
	var o := PackedVector2Array()
	for q in pts:
		o.append(at + q * s)
	return o


## The small inked icons. `at` is the icon's foot-centre area; s scales it.
func _icon(ci: CanvasItem, kind: String, at: Vector2, s: float) -> void:
	var light := Color(0.92, 0.86, 0.72)
	var shade := Color(0.74, 0.65, 0.5)
	match kind:
		"castle":
			_shape(ci, _at(_crenel(-13, -8, -7, 8, 2, 2.5), at, s), shade)
			_shape(ci, _at(_crenel(7, -8, 13, 8, 2, 2.5), at, s), shade)
			_shape(ci, _at(_crenel(-8, -2, 8, 8, 3, 2.2), at, s), light)
			_shape(ci, _at(_crenel(-4, -14, 4, 8, 2, 2.5), at, s), light)
			ci.draw_line(at + Vector2(0, -14) * s, at + Vector2(0, -21) * s, INK, 1.2, true)
			ci.draw_colored_polygon(_at(PackedVector2Array([Vector2(0, -21), Vector2(7, -19), Vector2(0, -17)]), at, s), Color(0.55, 0.2, 0.12))
			ci.draw_rect(Rect2(at + Vector2(-1.8, 3) * s, Vector2(3.6, 5) * s), INK)
			ci.draw_rect(Rect2(at + Vector2(-1, -9) * s, Vector2(2, 3) * s), INK)
		"hut", "inn", "farm":
			_shape(ci, _at(PackedVector2Array([Vector2(-5, -1), Vector2(5, -1), Vector2(5, 6), Vector2(-5, 6)]), at, s), light)
			_shape(ci, _at(PackedVector2Array([Vector2(-7, -1), Vector2(0, -8), Vector2(7, -1)]), at, s), Color(0.55, 0.33, 0.22))
			ci.draw_rect(Rect2(at + Vector2(-1.2, 2) * s, Vector2(2.4, 4) * s), INK)
			if kind == "inn":
				ci.draw_line(at + Vector2(5, 0) * s, at + Vector2(10, 0) * s, INK, 1.2, true)
				_shape(ci, _at(PackedVector2Array([Vector2(7, 1), Vector2(11, 1), Vector2(11, 5), Vector2(7, 5)]), at, s), GILT, 1.0)
			elif kind == "farm":
				for x in [-12.0, -9.0, 9.0, 12.0]:
					ci.draw_line(at + Vector2(x, 1) * s, at + Vector2(x, 6) * s, INK, 1.0, true)
				ci.draw_line(at + Vector2(-13, 3) * s, at + Vector2(-6, 3) * s, INK, 1.0, true)
				ci.draw_line(at + Vector2(6, 3) * s, at + Vector2(13, 3) * s, INK, 1.0, true)
		"tower":
			_shape(ci, _at(_crenel(-4, -12, 4, 6, 2, 2.0), at, s), light)
			ci.draw_rect(Rect2(at + Vector2(-1, -6) * s, Vector2(2, 3) * s), INK)
		"shrine":
			_shape(ci, _at(PackedVector2Array([Vector2(-2.5, -4), Vector2(2.5, -4), Vector2(2.5, 6), Vector2(-2.5, 6)]), at, s), light)
			_shape(ci, _at(PackedVector2Array([Vector2(-4.5, -4), Vector2(0, -9), Vector2(4.5, -4)]), at, s), GILT)
			ci.draw_line(at + Vector2(-5, 6) * s, at + Vector2(5, 6) * s, INK, 1.4, true)
		"cairn":
			_shape(ci, _at(PackedVector2Array([Vector2(-7, 6), Vector2(-5, 2), Vector2(5, 2), Vector2(7, 6)]), at, s), shade)
			_shape(ci, _at(PackedVector2Array([Vector2(-4.5, 2), Vector2(-3, -2), Vector2(3, -2), Vector2(4.5, 2)]), at, s), light)
			_shape(ci, _at(PackedVector2Array([Vector2(-2.5, -2), Vector2(-1, -5), Vector2(1.5, -5), Vector2(2.5, -2)]), at, s), shade)
			ci.draw_line(at + Vector2(0, -5) * s, at + Vector2(0, -13) * s, INK, 1.1, true)
			ci.draw_colored_polygon(_at(PackedVector2Array([Vector2(0, -13), Vector2(6, -11.5), Vector2(0, -10)]), at, s), Color(0.55, 0.2, 0.12))
		"bridge":
			var arc := PackedVector2Array()
			for i in 9:
				var tt := i / 8.0
				arc.append(at + Vector2(-8 + 16 * tt, -2.5 * sin(tt * PI)) * s)
			ci.draw_polyline(arc, INK, 1.6, true)
			ci.draw_polyline(_at(arc, Vector2(0, 4) * s, 1.0), INK, 1.0, true)
			for x in [-8.0, 8.0]:
				ci.draw_line(at + Vector2(x, 0) * s, at + Vector2(x * 1.25, 4) * s, INK, 1.2, true)
		"ford":
			for row in 3:
				var wv := PackedVector2Array()
				for i in 7:
					wv.append(at + Vector2(-6 + 2 * i, (row - 1) * 3.5 + (1.0 if i % 2 == 0 else -1.0)) * s)
				ci.draw_polyline(wv, Color(0.25, 0.32, 0.36), 1.1, true)
		"well":
			_shape(ci, _at(PackedVector2Array([Vector2(-4, 1), Vector2(4, 1), Vector2(4, 6), Vector2(-4, 6)]), at, s), shade)
			ci.draw_line(at + Vector2(-3, 1) * s, at + Vector2(-3, -5) * s, INK, 1.0, true)
			ci.draw_line(at + Vector2(3, 1) * s, at + Vector2(3, -5) * s, INK, 1.0, true)
			_shape(ci, _at(PackedVector2Array([Vector2(-5, -5), Vector2(0, -9), Vector2(5, -5)]), at, s), Color(0.55, 0.33, 0.22), 1.0)
		"npc":
			var dia := _at(PackedVector2Array([Vector2(0, -4), Vector2(3, 0), Vector2(0, 4), Vector2(-3, 0)]), at, s)
			_shape(ci, dia, GILT, 1.0)


## A cluster of inked peaks: lit west faces, hatched east faces.
func _mountain(ci: CanvasItem, at: Vector2, hgt: float, alpha: float) -> void:
	var ink := Color(INK, 0.85 * alpha)
	for pk in [[Vector2(-0.6, -0.1), 0.62], [Vector2(0.55, -0.05), 0.72], [Vector2(0.0, 0.18), 1.0]]:
		var hh: float = hgt * float(pk[1])
		var base: Vector2 = at + (pk[0] as Vector2) * hgt
		var l := base + Vector2(-0.85 * hh, 0)
		var k1 := base + Vector2(-0.35 * hh, -0.55 * hh)
		var top := base + Vector2(0.02 * hh, -hh)
		var k2 := base + Vector2(0.32 * hh, -0.6 * hh)
		var r := base + Vector2(0.9 * hh, 0)
		var mid := base + Vector2(0.12 * hh, 0)
		ci.draw_colored_polygon(PackedVector2Array([l, k1, top, k2, r]), Color(0.72, 0.62, 0.44, 0.95 * alpha))
		ci.draw_colored_polygon(PackedVector2Array([top, k2, r, mid]), Color(0.42, 0.33, 0.23, 0.9 * alpha))
		for i in range(1, 6):   # hatching down the shaded face
			var tt := i / 6.0
			var a := top.lerp(r, tt)
			ci.draw_line(a, a.lerp(mid, 0.55), Color(INK, 0.6 * alpha), 1.0, true)
		ci.draw_polyline(PackedVector2Array([l, k1, top, k2, r]), ink, 1.8, true)
		ci.draw_line(top, top.lerp(mid, 0.45), Color(INK, 0.6 * alpha), 1.0, true)


## A little sailing ship sketched in ink.
func _ship(ci: CanvasItem, at: Vector2, s: float) -> void:
	var hull := PackedVector2Array([Vector2(-24, -3), Vector2(-12, 0), Vector2(14, 0), Vector2(24, -5), Vector2(17, 7), Vector2(-15, 7)])
	_shape(ci, _at(hull, at, s), Color(0.42, 0.28, 0.17), 1.4)
	ci.draw_line(at + Vector2(0, 0) * s, at + Vector2(0, -38) * s, INK, 1.6, true)
	ci.draw_line(at + Vector2(-13, -1) * s, at + Vector2(-13, -24) * s, INK, 1.2, true)
	var sail := PackedVector2Array([Vector2(-11, -34), Vector2(11, -34), Vector2(13, -20), Vector2(12, -7), Vector2(-12, -7), Vector2(-10, -20)])
	_shape(ci, _at(sail, at, s), Color(0.9, 0.84, 0.7), 1.3)
	_shape(ci, _at(PackedVector2Array([Vector2(-13, -23), Vector2(-21, -6), Vector2(-13, -6)]), at, s), Color(0.84, 0.77, 0.62), 1.1)
	ci.draw_line(at + Vector2(-9, -27) * s, at + Vector2(9, -27) * s, Color(INK, 0.5), 1.0, true)
	ci.draw_line(at + Vector2(-10, -15) * s, at + Vector2(10, -15) * s, Color(INK, 0.5), 1.0, true)
	ci.draw_colored_polygon(_at(PackedVector2Array([Vector2(0, -38), Vector2(9, -36), Vector2(0, -34)]), at, s), Color(0.55, 0.2, 0.12))
	for i in 3:   # wake
		var wv := PackedVector2Array()
		for j in 6:
			wv.append(at + Vector2(-34 - i * 6 + j * 4, 10 + i * 3 + (1.2 if j % 2 == 0 else -1.2)) * s)
		ci.draw_polyline(wv, Color(INK, 0.55), 1.0, true)


## A sea serpent: three humps out of the water, a horned head and a curled tail.
func _serpent(ci: CanvasItem, at: Vector2, s: float) -> void:
	var skin := Color(0.36, 0.44, 0.36)
	for i in 3:
		var cx := -18.0 + i * 15.0
		var rr := 7.5 - i * 1.0
		var band := PackedVector2Array()
		for j in 13:
			var a := PI + PI * j / 12.0
			band.append(at + (Vector2(cx, 0) + Vector2(cos(a), sin(a)) * rr) * s)
		for j in 13:
			var a := TAU - PI * j / 12.0
			band.append(at + (Vector2(cx, 0) + Vector2(cos(a), sin(a)) * (rr - 3.6)) * s)
		_shape(ci, band, skin, 1.3)
	var head := PackedVector2Array([Vector2(26, 0), Vector2(27, -14), Vector2(31, -21), Vector2(41, -20), Vector2(44, -16),
		Vector2(35, -14), Vector2(31, -9), Vector2(30, 0)])
	_shape(ci, _at(head, at, s), skin, 1.3)
	ci.draw_line(at + Vector2(31, -21) * s, at + Vector2(28, -27) * s, INK, 1.3, true)
	ci.draw_rect(Rect2(at + Vector2(35, -19) * s, Vector2(2, 2) * s), INK)
	var tail := PackedVector2Array()
	for j in 14:
		var a := j * 0.45
		tail.append(at + (Vector2(-30, -4) + Vector2(-cos(a), -sin(a)) * (6.0 - j * 0.38)) * s)
	ci.draw_polyline(tail, INK, 1.4, true)
	for i in 4:
		var wv := PackedVector2Array()
		for j in 5:
			wv.append(at + Vector2(-30 + i * 17 + j * 3, 3 + (1.0 if j % 2 == 0 else -1.0)) * s)
		ci.draw_polyline(wv, Color(INK, 0.55), 1.0, true)


## An inked compass rose: eight points, half lit and half shaded, a double ring and N.
func _compass(ci: CanvasItem, c: Vector2, r: float) -> void:
	ci.draw_arc(c, r * 0.62, 0.0, TAU, 48, Color(INK, 0.8), 1.2, true)
	ci.draw_arc(c, r * 0.7, 0.0, TAU, 48, Color(GILT, 0.9), 2.0, true)
	for i in 8:
		var a := i * TAU / 8.0 - PI * 0.5
		var long := i % 2 == 0
		var tip := c + Vector2(cos(a), sin(a)) * (r if long else r * 0.58)
		var side := Vector2(cos(a + PI * 0.5), sin(a + PI * 0.5)) * (r * (0.16 if long else 0.11))
		var dark := Color(INK, 0.9) if long else Color(0.45, 0.33, 0.2)
		ci.draw_colored_polygon(PackedVector2Array([c, tip, c + side]), Color(0.9, 0.84, 0.7) if long else Color(0.8, 0.72, 0.56))
		ci.draw_colored_polygon(PackedVector2Array([c, tip, c - side]), dark)
		ci.draw_polyline(PackedVector2Array([c + side, tip, c - side]), INK, 1.0, true)
	var f := UITheme.title_font()
	ci.draw_string(f, c + Vector2(-7, -r - 6), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 19, INK)


## The title on a scroll ribbon: a gently arched band with notched tails folded behind it.
func _banner(ci: CanvasItem, top: Vector2, txt: String) -> void:
	var f := UITheme.title_font()
	var fs := 24
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + txt.length() * 2.0
	var hw := tw * 0.5 + 34.0
	var bh := 36.0
	var arch := 6.0
	var y0 := top.y - 18.0
	var cream := Color(0.9, 0.83, 0.66)
	for sd in [-1.0, 1.0]:   # tails behind
		var x0: float = top.x + sd * (hw - 10.0)
		var x1: float = top.x + sd * (hw + 38.0)
		var ty := y0 + 12.0
		var tail := PackedVector2Array([Vector2(x0, ty), Vector2(x1, ty), Vector2(x1 - sd * 12.0, ty + bh * 0.5), Vector2(x1, ty + bh),
			Vector2(x0, ty + bh)])
		_shape(ci, tail, cream.darkened(0.16), 1.4)
		var fold := PackedVector2Array([Vector2(top.x + sd * hw, y0 + bh), Vector2(x0, ty + bh), Vector2(top.x + sd * hw, ty + bh)])
		ci.draw_colored_polygon(fold, Color(0.42, 0.3, 0.18))
		ci.draw_polyline(_closed(fold), INK, 1.2, true)
	var band := PackedVector2Array()
	var n := 20
	for i in n + 1:
		var tt := float(i) / n
		band.append(Vector2(top.x - hw + 2.0 * hw * tt, y0 - arch * sin(tt * PI)))
	for i in n + 1:
		var tt := 1.0 - float(i) / n
		band.append(Vector2(top.x - hw + 2.0 * hw * tt, y0 + bh - arch * sin(tt * PI)))
	_shape(ci, band, cream, 1.6)
	var inner := PackedVector2Array()
	for i in n + 1:
		var tt := float(i) / n
		inner.append(Vector2(top.x - hw + 8.0 + (2.0 * hw - 16.0) * tt, y0 + 4.0 - arch * sin(tt * PI)))
	ci.draw_polyline(inner, Color(GILT, 0.9), 1.2, true)
	var inner2 := PackedVector2Array()
	for q in inner:
		inner2.append(q + Vector2(0, bh - 8.0))
	ci.draw_polyline(inner2, Color(GILT, 0.9), 1.2, true)
	_spaced(ci, f, Vector2(top.x, y0 + bh * 0.5 - arch * 0.9 - 1.0), txt, fs, 2.0, INK)


## Open water for the ship and the serpent: the sea on each side of the island, clear of land all round.
func _find_sea_marks() -> void:
	if _sea_done or _sheet.size.x < 10.0:
		return
	_sea_done = true
	_sea_marks.clear()
	var k := minf(_view().size.x / rect.size.x, _view().size.y / rect.size.y)
	var half := _view().size / k * 0.5 - Vector2(40, 40) / k
	var c := rect.get_center()
	var want := [[c + Vector2(-half.x * 0.7, half.y * 0.45), "ship"], [c + Vector2(half.x * 0.7, -half.y * 0.3), "serpent"]]
	for wnt in want:
		var best := Vector2.INF
		var bd := INF
		var gx := -half.x
		while gx <= half.x:
			var gy := -half.y * 0.85
			while gy <= half.y * 0.85:
				var q := c + Vector2(gx, gy)
				var dd: float = q.distance_squared_to(wnt[0])
				if dd < bd and (gx < 0.0) == (wnt[1] == "ship") and _open_sea(q, 34.0 / k):
					bd = dd
					best = q
				gy += 20.0
			gx += 20.0
		if best != Vector2.INF:
			_sea_marks.append([best, wnt[1]])


func _open_sea(q: Vector2, r: float) -> bool:
	for i in 13:
		var p := q if i == 0 else q + Vector2.from_angle(i * TAU / 12.0) * r
		var c := ((p - rect.position) / RES).floor()
		if c.x >= 0 and c.y >= 0 and c.x < _mw and c.y < _mh and _code[int(c.y) * _mw + int(c.x)] > 90:
			return false
	return true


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
	ci.draw_colored_polygon(inner, Color(0.95, 0.78, 0.3))


## The monster areas the current kill step wants hunted (QuestLog.hunt_areas).
func _hunt() -> Array:
	return hub.quests.hunt_areas() if hub.quests != null else []


## A hunting ground: a red-ochre wash with a dashed ink rim (at least 10 px across) and its name under it.
func _draw_area(ci: CanvasItem, at: Vector2, rad: float, nm: String, s: float) -> void:
	rad = maxf(rad, 10.0 * s)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.004)
	ci.draw_circle(at, rad, Color(0.62, 0.16, 0.08, 0.2 + 0.1 * pulse))
	var n := 18
	for i in n:   # dashes
		var a0 := TAU * i / n
		ci.draw_arc(at, rad, a0, a0 + TAU / n * 0.6, 4, Color(0.45, 0.1, 0.05, 0.9), 2.0 * s, true)
	_text(ci, UITheme.body_font(), at + Vector2(0, rad + 11.0 * s), nm, int(13 * s), Color(0.45, 0.1, 0.05))


## The quest's goal: an inked ring with a "!" (where QuestLog.target_position() says).
func _draw_quest(ci: CanvasItem, place: Callable, s: float) -> void:
	if hub.quests == null:
		return
	var t := hub.quests.target_position()
	if t == Vector3.INF:
		return
	var at: Vector2 = place.call(Vector2(t.x, t.z))
	var pulse := 1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.006)
	ci.draw_circle(at, 9.0 * s * pulse, Color(0.55, 0.16, 0.08, 0.85))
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
	_mini_mat.set_shader_parameter("span", Vector2.ONE * mini_span / rect.size)
	_mini_mat.set_shader_parameter("px_m", 2.0 * mini_span / MINI)
	_mini.get_parent().visible = not _full.visible and not hub.dialog_open
	if Engine.get_process_frames() % 3 == 0:   # (the markers at ~20 Hz: a redraw costs ~1 ms)
		_mini.queue_redraw()
	if _full.visible:
		_live.queue_redraw()
		if hub.player != null and _ink_hero != Vector2.INF \
				and Vector2(hub.player.position.x, hub.player.position.z).distance_to(_ink_hero) * _scale() > 30.0:
			_ink.queue_redraw()
		# (while the right button turns the camera the mouse is captured and its motion is routed to the
		# screen's centre, i.e. the sheet: let it through to the hero's controller then)
		_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
			else Control.MOUSE_FILTER_STOP


func _unhandled_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	if (ev as InputEventKey).physical_keycode == KEY_M and not hub.dialog_open and not hub.ui_blocked:
		toggle()
		get_viewport().set_input_as_handled()


## Esc and = / − reach the map before the world (the hero's controller stays live while the map is open,
## so its own Esc — clear the target, leave — must not fire as well). Chat typing gets keys first (GUI).
func _shortcut_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed or hub.dialog_open:
		return
	var key := (ev as InputEventKey).physical_keycode
	if key == KEY_ESCAPE and _full.visible and not ev.echo:
		toggle()
		get_viewport().set_input_as_handled()
	elif key in [KEY_EQUAL, KEY_KP_ADD, KEY_MINUS, KEY_KP_SUBTRACT]:
		var zin := key == KEY_EQUAL or key == KEY_KP_ADD
		if _full.visible:
			_zoom_by(1.2 if zin else 1.0 / 1.2, Vector2.INF)
		else:
			_mini_zoom(1.0 / 1.15 if zin else 1.15)
		get_viewport().set_input_as_handled()
