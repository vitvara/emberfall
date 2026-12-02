class_name DungeonMap
extends WorldMap
## The dungeon's map (H10): the island map's look (WorldMap: ink, parchment, gilt rim, the hero's arrow, the
## labels and buttons) over a DungeonWorld's rooms and tunnels instead of the island terrain.
##   the minimap   a small round window in the top-right corner, north up, centred on the hero: the warren
##                 as pale hand-inked floor on dark rock, the party, the packs still alive, the entrance, the
##                 boss's room (a skull) and, once he falls, the way out; mouse wheel or = / − zoom it
##   the full map  M (Esc closes): the whole warren on a parchment sheet, rooms named, the same markers
## Positions are the dungeon's x/z (north = −z, deeper in = up the map).

const MINI_D := 150.0           # minimap diameter (px)
const SPAN_MIN := 16.0          # minimap zoom range: metres from its centre to the rim
const SPAN_MAX := 70.0
const ROCK_INK := Color(0.29, 0.22, 0.15)    # the rock round the warren
const FLOOR := Color(0.88, 0.8, 0.62)        # the floor (rooms and tunnels)
const PACK := Color(0.62, 0.14, 0.07)
const GATE := Color(0.35, 0.85, 0.3)

static var span := 36.0          # minimap: metres from its centre to the rim (kept for the session)

var dw: DungeonWorld
var _shapes: Array = []          # PackedVector2Array (metres): every room and tunnel floor, hand-wobbled
var _names: Array = []           # [Vector2 middle of the room's north edge, room name]
var _bounds := Rect2()
var _boss_room := Vector2.ZERO
var _mroot: Control
var _disc: Control
var _cave: Control
var _rim: Control
var _fsheet: Control
var _fcave: Control


func setup_dungeon(world: DungeonWorld) -> void:
	dw = world
	layer = 5
	_shape_cave()
	_build_dmini()
	_build_dfull()
	if "--map" in OS.get_cmdline_user_args():   # (dev: open the full map, e.g. for a screenshot)
		get_tree().create_timer(2.0).timeout.connect(func():
			toggle()
			print("[map] dungeon map open: %s" % _full.visible))


## The floor outlines in metres: rooms with wobbly hand-drawn edges, tunnels as wobbly strips.
func _shape_cave() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(dw.d.get("id", "")) + "map")
	_bounds = dw.rooms[0] as Rect2
	var L: Dictionary = dw.d["layout"]
	for i in dw.rooms.size():
		var r := dw.rooms[i] as Rect2
		_bounds = _bounds.merge(r)
		var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		var pts := PackedVector2Array()
		for k in 4:
			var a: Vector2 = corners[k]
			var b: Vector2 = corners[(k + 1) % 4]
			var n := maxi(2, ceili(a.distance_to(b) / 2.5))
			var out := (b - a).normalized().orthogonal() * -1.0
			for j in n:
				var w := rng.randf_range(-0.35, 0.35) if j > 0 else rng.randf_range(-0.6, 0.1)   # (corners pulled in a little)
				pts.append(a.lerp(b, float(j) / n) + out * w)
		_shapes.append(pts)
		var id := String((L["rooms"][i] as Dictionary).get("id", ""))
		_names.append([Vector2(r.get_center().x, r.position.y + 2.0), id.replace("_", " ").capitalize().replace("Kings", "King's")])
	if not dw.outline.is_empty():
		# H11: the cave's real floor edge (the same field the walls stand on), thinned to ~2 m steps
		var cs: Array = []
		for loop in dw.outline:
			var lp := loop as PackedVector2Array
			var pts := PackedVector2Array()
			for k in range(0, lp.size(), 2):
				pts.append(lp[k])
				_bounds = _bounds.expand(lp[k])
			if not Geometry2D.triangulate_polygon(pts).is_empty():
				cs.append(pts)
		if not cs.is_empty():
			_shapes = cs
			_bounds = _bounds.grow(6.0)
			var bh0: Vector3 = (dw.boss.brain as MobBrain).home if dw.boss.brain is MobBrain else dw.boss.position
			_boss_room = Vector2(bh0.x, bh0.z)
			return
		push_warning("dungeon map: outline did not triangulate, drawing the rooms")
	for t in dw.tunnels:
		var a: Vector2 = t[0]
		var b: Vector2 = t[1]
		var dir := (b - a).normalized()
		var nrm := dir.orthogonal()
		var n := maxi(2, ceili(a.distance_to(b) / 3.0))
		var left := PackedVector2Array()
		var right := PackedVector2Array()
		for j in n + 1:
			var p := a.lerp(b, float(j) / n)
			left.append(p + nrm * (DungeonWorld.TUNNEL_HW + rng.randf_range(-0.3, 0.3)))
			right.append(p - nrm * (DungeonWorld.TUNNEL_HW + rng.randf_range(-0.3, 0.3)))
		right.reverse()
		left.append_array(right)
		_shapes.append(left)
	_bounds = _bounds.grow(6.0)
	var bh: Vector3 = (dw.boss.brain as MobBrain).home if dw.boss.brain is MobBrain else dw.boss.position
	_boss_room = Vector2(bh.x, bh.z)   # (his throne: the mark stays put while he walks)


# ------------------------------------------------------------------ the minimap

func _build_dmini() -> void:
	_mroot = Control.new()
	_mroot.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_mroot.offset_left = -16.0 - MINI_D
	_mroot.offset_right = -16.0
	_mroot.offset_top = 16.0
	_mroot.offset_bottom = 16.0 + MINI_D
	_mroot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_mroot)
	_disc = WorldMap._Round.new()   # (draws the dark rock disc; its children are clipped to it)
	_disc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_disc.mouse_filter = Control.MOUSE_FILTER_PASS
	_disc.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	_disc.draw.connect(func():
		var c := Vector2(MINI_D, MINI_D) * 0.5
		_disc.draw_circle(c, MINI_D * 0.5, ROCK_INK))
	_disc.gui_input.connect(func(ev: InputEvent):
		var mb := ev as InputEventMouseButton
		if mb != null and mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_span_by(1.0 / 1.15 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.15)
			_disc.accept_event())
	_mroot.add_child(_disc)
	_cave = Control.new()
	_cave.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cave.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cave.draw.connect(_draw_dmini)
	_disc.add_child(_cave)
	_rim = Control.new()
	_rim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rim.draw.connect(_draw_rim)
	_mroot.add_child(_rim)


func _span_by(f: float) -> void:
	span = clampf(span * f, SPAN_MIN, SPAN_MAX)


func _draw_dmini() -> void:
	if dw.player == null:
		return
	var c := Vector2(MINI_D, MINI_D) * 0.5
	var k := MINI_D * 0.5 / span
	var p := Vector2(dw.player.position.x, dw.player.position.z)
	_draw_cave(_cave, c - p * k, k, false)
	_draw_arrow(_cave, c, dw.player.rotation.y, 8.0)


func _draw_rim() -> void:
	var c := Vector2(MINI_D, MINI_D) * 0.5
	var r := MINI_D * 0.5
	# (the soft darkening toward the rim, as the island's minimap)
	for i in 6:
		_rim.draw_arc(c, r - 4.0 - i * 2.5, 0.0, TAU, 64, Color(0.05, 0.03, 0.02, 0.16 - i * 0.025), 2.5, true)
	_rim.draw_arc(c, r - 1.5, 0.0, TAU, 72, Color(0.12, 0.08, 0.05), 5.0, true)
	_rim.draw_arc(c, r - 3.5, 0.0, TAU, 72, GILT, 2.0, true)
	var tf := UITheme.title_font()
	_rim.draw_string_outline(tf, c + Vector2(-5, -r + 18), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, PAPER * Color(1, 1, 1, 0.7))
	_rim.draw_string(tf, c + Vector2(-5, -r + 18), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, INK)


## The warren and its markers on `ci`: world (x, z) → origin + (x, z) * k. full: room names, bigger glyphs.
func _draw_cave(ci: CanvasItem, origin: Vector2, k: float, full: bool) -> void:
	# The floor: an ink pass under a fill pass, so overlapping rooms and tunnels show one outline
	ci.draw_set_transform(origin, 0.0, Vector2(k, k))
	var ink_w := 3.0 / k
	for s in _shapes:
		var closed := PackedVector2Array(s)
		closed.append(s[0])
		ci.draw_polyline(closed, INK, ink_w, true)
	for s in _shapes:
		ci.draw_colored_polygon(s, FLOOR)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var at := func(q: Vector2) -> Vector2: return origin + q * k
	var g := 1.25 if full else 0.85
	var font := UITheme.body_font()
	if full:
		for nm in _names:
			_text(ci, font, at.call(nm[0]) + Vector2(0, 14), String(nm[1]), 15, INK)   # (just inside the north wall)
	# The entrance and (open) the way out: a small arched door with the green curtain in it
	_gate(ci, at.call(Vector2(dw.door.x, dw.door.z)), g, true)
	if dw.exit_open:
		_gate(ci, at.call(Vector2(dw.exit_pos.x, dw.exit_pos.z)), g, true)
	# The boss's room: a skull (struck through once he is dead)
	_skull(ci, at.call(_boss_room), g * 1.15, dw.boss == null or not dw.boss.alive)
	# Packs still alive (not the boss): a red-ochre diamond at the middle of what is left of each
	for pk in dw.packs:
		if pk["dead"] or pk["boss"]:
			continue
		var live: Array = (pk["mobs"] as Array).filter(func(m): return m.alive)
		if live.is_empty():
			continue
		var mid := Vector2.ZERO
		for m in live:
			mid += Vector2(m.position.x, m.position.z)
		_diamond(ci, at.call(mid / live.size()), 5.0 * g, PACK)
	# The party (the hero is the arrow)
	for u in dw.party_all():
		if u == dw.player:
			continue
		var q: Vector2 = at.call(Vector2(u.position.x, u.position.z))
		if u.alive:
			_diamond(ci, q, 4.0 * g, Color(u.color, 1.0).lerp(Color(0.95, 0.85, 0.5), 0.35))
		else:
			ci.draw_line(q + Vector2(-3, -3) * g, q + Vector2(3, 3) * g, INK, 2.0, true)
			ci.draw_line(q + Vector2(3, -3) * g, q + Vector2(-3, 3) * g, INK, 2.0, true)
	if full:
		_draw_arrow(ci, at.call(Vector2(dw.player.position.x, dw.player.position.z)), dw.player.rotation.y, 10.0)


func _diamond(ci: CanvasItem, at: Vector2, s: float, fill: Color) -> void:
	var pts := PackedVector2Array([at + Vector2(0, -s), at + Vector2(s * 0.8, 0), at + Vector2(0, s), at + Vector2(-s * 0.8, 0)])
	_shape(ci, pts, fill, 1.4)


## A small stone door: square jambs, a pointed arch, the green energy curtain inside.
func _gate(ci: CanvasItem, at: Vector2, s: float, lit: bool) -> void:
	var outer := PackedVector2Array([Vector2(-7, 6), Vector2(-7, -3), Vector2(-4, -8), Vector2(0, -10), Vector2(4, -8),
		Vector2(7, -3), Vector2(7, 6)])
	_shape(ci, _at(outer, at, s), Color(0.62, 0.58, 0.5), 1.4)
	var inner := PackedVector2Array([Vector2(-4, 6), Vector2(-4, -2), Vector2(-2, -5.5), Vector2(0, -6.5), Vector2(2, -5.5),
		Vector2(4, -2), Vector2(4, 6)])
	ci.draw_colored_polygon(_at(inner, at, s), GATE if lit else Color(0.2, 0.2, 0.18))


## The boss's mark: a faceted skull (crown, cheeks, jaw), hollow eyes; dead: inked through.
func _skull(ci: CanvasItem, at: Vector2, s: float, dead: bool) -> void:
	var head := PackedVector2Array([Vector2(-6, 2), Vector2(-7, -3), Vector2(-5, -7), Vector2(0, -9), Vector2(5, -7),
		Vector2(7, -3), Vector2(6, 2), Vector2(3.5, 3.5), Vector2(3.5, 6.5), Vector2(-3.5, 6.5), Vector2(-3.5, 3.5)])
	_shape(ci, _at(head, at, s), Color(0.93, 0.88, 0.76) if not dead else Color(0.7, 0.66, 0.58), 1.5)
	for sx in [-1.0, 1.0]:
		ci.draw_colored_polygon(_at(PackedVector2Array([Vector2(sx * 3.2, -3.2), Vector2(sx * 1.4, -1.4),
			Vector2(sx * 3.0, 0.6), Vector2(sx * 4.6, -1.2)]), at, s), Color(0.55, 0.08, 0.04) if not dead else INK)
	ci.draw_colored_polygon(_at(PackedVector2Array([Vector2(0, 0.6), Vector2(0.9, 2.4), Vector2(-0.9, 2.4)]), at, s), INK)
	for x in [-1.6, 0.0, 1.6]:
		ci.draw_line(at + Vector2(x, 4.0) * s, at + Vector2(x, 6.5) * s, INK, 1.0, true)
	if dead:
		ci.draw_line(at + Vector2(-9, -9) * s, at + Vector2(9, 8) * s, INK, 2.5, true)


# ------------------------------------------------------------------ the full map (M)

func _build_dfull() -> void:
	_full = Control.new()
	_full.set_anchors_preset(Control.PRESET_FULL_RECT)
	_full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full.visible = false
	add_child(_full)
	_fsheet = Panel.new()
	_fsheet.add_theme_stylebox_override("panel", UITheme.parchment())
	_fsheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full.add_child(_fsheet)
	_fcave = Control.new()
	_fcave.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fcave.draw.connect(_draw_dfull)
	_fsheet.add_child(_fcave)
	get_viewport().size_changed.connect(_dlayout)
	_dlayout()


## The sheet: the warren's shape at ~78% of the screen's height, centred.
func _dlayout() -> void:
	var vs := get_viewport().get_visible_rect().size
	var h := roundf(vs.y * 0.78)
	var w := clampf(roundf(h * (_bounds.size.x + 20.0) / (_bounds.size.y + 24.0)), 300.0, vs.x - 80.0)
	_fsheet.position = Vector2(roundf((vs.x - w) * 0.5), roundf(vs.y * 0.09))
	_fsheet.size = Vector2(w, h)
	_fcave.position = Vector2.ZERO
	_fcave.size = Vector2(w, h)


func _draw_dfull() -> void:
	var sz := _fcave.size
	var view := Rect2(Vector2(28, 64), sz - Vector2(56, 92))
	var k := minf(view.size.x / _bounds.size.x, view.size.y / _bounds.size.y)
	var origin := view.get_center() - _bounds.get_center() * k
	# The rock: a dark inked plate behind the warren
	var rock := Rect2(origin + _bounds.position * k, _bounds.size * k)
	_fcave.draw_rect(rock, Color(ROCK_INK, 0.85))
	_fcave.draw_rect(rock, INK, false, 2.0)
	_draw_cave(_fcave, origin, k, true)
	_spaced(_fcave, UITheme.title_font(), Vector2(sz.x * 0.5, 34), String(dw.d.get("name", "")).to_upper(), 20, 3.0, INK)
	_text(_fcave, UITheme.body_font(), Vector2(sz.x * 0.5, sz.y - 16), "M or Esc closes", 12, Color(INK, 0.7))


func toggle() -> void:
	_full.visible = not _full.visible
	if _full.visible:
		_dlayout()


# ------------------------------------------------------------------ per frame and keys

func _process(_d: float) -> void:
	if dw == null or dw.player == null:
		return
	_mroot.visible = not _full.visible
	if Engine.get_process_frames() % 3 == 0:   # (the markers at ~20 Hz)
		if _full.visible:
			_fcave.queue_redraw()
		else:
			_cave.queue_redraw()


func _unhandled_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	if (ev as InputEventKey).physical_keycode == KEY_M:
		toggle()
		get_viewport().set_input_as_handled()


func _shortcut_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed:
		return
	var key := (ev as InputEventKey).physical_keycode
	if key == KEY_ESCAPE and _full.visible and not ev.echo:
		toggle()
		get_viewport().set_input_as_handled()
	elif key in [KEY_EQUAL, KEY_KP_ADD, KEY_MINUS, KEY_KP_SUBTRACT] and not _full.visible:
		_span_by(1.0 / 1.15 if key == KEY_EQUAL or key == KEY_KP_ADD else 1.15)
		get_viewport().set_input_as_handled()
