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

const OUTLINE := Color(0.24, 0.13, 0.06)      # the full map's thick dark-brown cave outline
const GOLD := Color(0.93, 0.76, 0.34)
const GLOWS := [Color(0.9, 0.5, 0.1), Color(0.85, 0.3, 0.12), Color(0.7, 0.2, 0.35), Color(0.8, 0.15, 0.1)]   # per room

static var span := 36.0          # minimap: metres from its centre to the rim (kept for the session)

var dw: DungeonWorld
var _shapes: Array = []          # PackedVector2Array (metres): every room and tunnel floor, hand-wobbled
var _names: Array = []           # [Vector2 middle of the room's north edge, room name]
var _bounds := Rect2()
var _pack_mid := {}              # pack index → where it stood (the full map keeps a cleared pack's mark there)
var _torn := PackedVector2Array()     # the full map's sheet: its ragged outline (sheet px)
var _stains: Array = []               # [centre, radius, alpha]: age blotches on the paper
var _close_btn: Button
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
	var ink_w := (6.5 if full else 3.0) / k   # (full: the thick dark-brown outline of a hand-inked plan)
	for s in _shapes:
		var closed := PackedVector2Array(s)
		closed.append(s[0])
		if full:
			ci.draw_polyline(closed, Color(OUTLINE, 0.22), ink_w * 2.1, true)   # (a soft shadow of the outline)
		ci.draw_polyline(closed, OUTLINE if full else INK, ink_w, true)
	for s in _shapes:
		ci.draw_colored_polygon(s, FLOOR)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var at := func(q: Vector2) -> Vector2: return origin + q * k
	var g := 1.25 if full else 0.85
	var font := UITheme.body_font()
	if full:
		for nm in _names:   # (small gold capitals just inside the north wall)
			_gold_caps(ci, at.call(nm[0]) + Vector2(0, 16), String(nm[1]).to_upper())
	# The entrance and (open) the way out: a small arched door with the green curtain in it
	_gate(ci, at.call(Vector2(dw.door.x, dw.door.z)), g, true)
	if dw.exit_open:
		_gate(ci, at.call(Vector2(dw.exit_pos.x, dw.exit_pos.z)), g, true)
	# The boss's room: a skull (struck through once he is dead), with a red glow on the full map
	var boss_dead := dw.boss == null or not dw.boss.alive
	if full and not boss_dead:
		_glow(ci, at.call(_boss_room), 34.0, Color(0.75, 0.1, 0.05))
	_skull(ci, at.call(_boss_room), g * 1.15, boss_dead)
	# Packs: the minimap keeps its red-ochre diamond for what is still alive; the full map has a small skull in a
	# tinted glow per room (a cleared pack dims and is struck through, the mark stays where the pack stood)
	for i in dw.packs.size():
		var pk: Dictionary = dw.packs[i]
		if pk["boss"]:
			continue
		var live: Array = (pk["mobs"] as Array).filter(func(m): return is_instance_valid(m) and m.alive)
		if not live.is_empty():
			var mid := Vector2.ZERO
			for m in live:
				mid += Vector2(m.position.x, m.position.z)
			_pack_mid[i] = mid / live.size()
		elif not _pack_mid.has(i):
			continue
		var cleared := live.is_empty()
		if not full:
			if not cleared:
				_diamond(ci, at.call(_pack_mid[i]), 5.0 * g, PACK)
			continue
		var q: Vector2 = at.call(_pack_mid[i])
		if not cleared:
			_glow(ci, q, 22.0, GLOWS[_room_of(_pack_mid[i]) % GLOWS.size()])
		_skull(ci, q, 0.62, cleared, 0.4 if cleared else 1.0)
	# The party (the hero is the arrow)
	for u in dw.party_all():
		if u == dw.player:
			continue
		var q: Vector2 = at.call(Vector2(u.position.x, u.position.z))
		if full:
			if u.alive:
				_party_arrow(ci, q, u.rotation.y, 7.0, u.color)
			else:
				ci.draw_line(q + Vector2(-4, -4), q + Vector2(4, 4), INK, 2.0, true)
				ci.draw_line(q + Vector2(4, -4), q + Vector2(-4, 4), INK, 2.0, true)
		elif u.alive:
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
func _skull(ci: CanvasItem, at: Vector2, s: float, dead: bool, alpha := 1.0) -> void:

	var head := PackedVector2Array([Vector2(-6, 2), Vector2(-7, -3), Vector2(-5, -7), Vector2(0, -9), Vector2(5, -7),
		Vector2(7, -3), Vector2(6, 2), Vector2(3.5, 3.5), Vector2(3.5, 6.5), Vector2(-3.5, 6.5), Vector2(-3.5, 3.5)])
	_shape(ci, _at(head, at, s), Color(0.93, 0.88, 0.76, alpha) if not dead else Color(0.7, 0.66, 0.58, alpha), 1.5)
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
	_fsheet = Control.new()   # (H12: drawn by hand, no stylebox: burnt torn edges)
	_fsheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fsheet.draw.connect(_draw_sheet)
	_full.add_child(_fsheet)
	_fcave = Control.new()
	_fcave.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fcave.draw.connect(_draw_dfull)
	_fsheet.add_child(_fcave)
	_close_btn = _ink_button("X", 28.0, 16)
	_close_btn.pressed.connect(toggle)
	_fsheet.add_child(_close_btn)
	get_viewport().size_changed.connect(_dlayout)
	_dlayout()


## The sheet: a wide landscape page ~80% of the screen's height, centred; the plan on its left, the boss's sketch right.
func _dlayout() -> void:
	var vs := get_viewport().get_visible_rect().size
	var h := roundf(vs.y * 0.78)
	var w := clampf(roundf(h * 1.4), 400.0, vs.x - 60.0)
	_fsheet.position = Vector2(roundf((vs.x - w) * 0.5), roundf((vs.y - h) * 0.32))
	_fsheet.size = Vector2(w, h)
	_fcave.position = Vector2.ZERO
	_fcave.size = Vector2(w, h)
	_close_btn.position = Vector2(w - 62.0, 34.0)
	# the ragged outline: round the rectangle in ~20 px steps, each point jittered in/out
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(dw.d.get("id", "")) + "sheet") if dw != null else 7
	_torn = PackedVector2Array()
	var m := 22.0
	var corners := [Vector2(m, m), Vector2(w - m, m), Vector2(w - m, h - m), Vector2(m, h - m)]
	for c in 4:
		var a: Vector2 = corners[c]
		var b: Vector2 = corners[(c + 1) % 4]
		var n := maxi(4, int(a.distance_to(b) / 20.0))
		var out := (b - a).normalized().orthogonal() * -1.0
		for i in n:
			_torn.append(a.lerp(b, float(i) / n) + out * rng.randf_range(-9.0, 7.0) * (1.0 if i % 5 else 1.8))
	_stains.clear()
	for i in 14:
		_stains.append([Vector2(rng.randf_range(60, w - 60), rng.randf_range(60, h - 60)), rng.randf_range(14, 70), rng.randf_range(0.05, 0.12)])


## Aged parchment: a shadow, a burnt rim that fades into the paper (concentric offsets), tea stains, then the
## banner with the dungeon's name on it, a corner flourish and the boss's faint sketch on the right.
func _draw_sheet() -> void:
	var sz := _fsheet.size
	var sh := PackedVector2Array()
	for q in _torn:
		sh.append(q + Vector2(6, 9))
	_fsheet.draw_colored_polygon(sh, Color(0, 0, 0, 0.4))
	var paper := Color(0.87, 0.77, 0.56)
	var burn := Color(0.1, 0.05, 0.02)
	var steps := 11
	for i in steps:
		var off := Geometry2D.offset_polygon(_torn, -float(i) * 4.2)
		if off.is_empty():
			break
		var f := pow(1.0 - float(i) / steps, 2.2)
		var col := paper.lerp(burn, f)
		if i == 0:
			col = burn
		for poly in off:
			if not Geometry2D.triangulate_polygon(poly).is_empty():
				_fsheet.draw_colored_polygon(poly, col)
	for st in _stains:   # (soft blotches: stacked discs, bigger and fainter outward)
		for j in 4:
			_fsheet.draw_circle(st[0], st[1] * (1.0 - 0.22 * j), Color(0.45, 0.3, 0.12, st[2] * 0.4))
	_fsheet.draw_polyline(_closed(_torn), Color(0.05, 0.02, 0.01, 0.8), 2.0, true)
	_corner_flourish(Vector2(50, 50), 1.0)
	_corner_flourish(Vector2(sz.x - 50, sz.y - 50), -1.0)
	# the boss's sketch and what to watch for, in the right-hand column
	var col_x := sz.x * 0.66
	_boss_sketch(Vector2(col_x, sz.y * 0.2), sz.x * 0.3)
	# the name on a ribbon banner across the top
	_name_ribbon(Vector2(sz.x * 0.5, 62.0), String(dw.d.get("name", "")).to_upper())


## A swallow-tailed ribbon (dark red, gilt edge) with the name in cream capitals.
func _name_ribbon(at: Vector2, txt: String) -> void:
	var font := UITheme.title_font()
	var fs := 24
	var tw := _spaced_width(font, txt, fs, 3.0)
	var hw := tw * 0.5 + 40.0
	var hh := 21.0
	var body := PackedVector2Array([at + Vector2(-hw, -hh), at + Vector2(hw, -hh), at + Vector2(hw, hh), at + Vector2(-hw, hh)])
	for sx in [-1.0, 1.0]:
		var tail := PackedVector2Array([at + Vector2(sx * (hw - 4), -hh + 7), at + Vector2(sx * (hw + 34), -hh + 7),
			at + Vector2(sx * (hw + 20), 7), at + Vector2(sx * (hw + 34), hh + 7), at + Vector2(sx * (hw - 4), hh + 7)])
		_shape(_fsheet, tail, Color(0.36, 0.07, 0.05), 2.0)
		_fsheet.draw_colored_polygon(PackedVector2Array([at + Vector2(sx * (hw - 4), hh), at + Vector2(sx * (hw - 4), hh + 7),
			at + Vector2(sx * (hw - 14), hh)]), Color(0.15, 0.02, 0.02))
	_shape(_fsheet, body, Color(0.55, 0.11, 0.07), 2.5)
	_fsheet.draw_polyline(_closed(PackedVector2Array([at + Vector2(-hw + 5, -hh + 5), at + Vector2(hw - 5, -hh + 5),
		at + Vector2(hw - 5, hh - 5), at + Vector2(-hw + 5, hh - 5)])), Color(GOLD, 0.8), 1.5, true)
	var p := at + Vector2(-tw * 0.5, fs * 0.34)
	for ch in txt:
		_fsheet.draw_string_outline(font, p, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0.1, 0.01, 0.01))
		_fsheet.draw_string(font, p, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.97, 0.9, 0.7))
		p.x += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 3.0


## A corner ornament: nested quarter arcs with beads, opening toward the page's middle (dir -1 = the far corner).
func _corner_flourish(c: Vector2, dir: float) -> void:
	var a0 := 0.0 if dir > 0 else PI
	for i in 4:
		var r := 14.0 + 11.0 * i
		_fsheet.draw_arc(c, r, a0, a0 + PI * 0.5, 14, Color(OUTLINE, 0.6 - 0.08 * i), 2.2 if i % 2 == 0 else 1.2, true)
	for i in 3:
		_fsheet.draw_circle(c + Vector2.from_angle(a0 + PI * 0.5 * (0.2 + 0.3 * i)) * 58.0, 2.6, Color(OUTLINE, 0.65))
	_fsheet.draw_circle(c, 5.0, Color(GOLD, 0.9))
	_fsheet.draw_arc(c, 5.0, 0, TAU, 12, OUTLINE, 1.5, true)


## The Rat King in ink, faint (side view facing left): hunched body, big ears, small rats on his back and knotted
## on his tail; under it what the fight asks (from DUNGEONS.md).
func _boss_sketch(at: Vector2, width: float) -> void:
	var k := width / 125.0
	var ink := Color(OUTLINE, 0.42)
	var body := PackedVector2Array([Vector2(2, 34), Vector2(9, 27), Vector2(14, 20), Vector2(17, 8), Vector2(23, 19), Vector2(32, 18),
		Vector2(46, 12), Vector2(62, 10), Vector2(78, 16), Vector2(88, 28), Vector2(90, 40), Vector2(82, 51), Vector2(62, 55),
		Vector2(42, 55), Vector2(28, 53), Vector2(17, 47), Vector2(8, 42)])
	_fsheet.draw_polyline(_closed(_at(body, at, k)), ink, 2.2, true)
	var tail := PackedVector2Array([Vector2(90, 40), Vector2(100, 50), Vector2(110, 44), Vector2(120, 54), Vector2(112, 66), Vector2(100, 64)])
	_fsheet.draw_polyline(_at(tail, at, k), ink, 2.0, true)
	for leg in [[Vector2(28, 53), Vector2(26, 66), Vector2(32, 68)], [Vector2(70, 55), Vector2(72, 67), Vector2(78, 69)],
			[Vector2(20, 48), Vector2(14, 64), Vector2(20, 66)]]:
		_fsheet.draw_polyline(_at(PackedVector2Array(leg), at, k), ink, 1.8, true)
	_fsheet.draw_arc(at + Vector2(10, 29) * k, 2.2 * k, 0, TAU, 8, Color(0.6, 0.1, 0.05, 0.6), 2.0, true)
	# the small rats: little hunched ovals with a pointed nose and a tail
	for c in [Vector2(40, 8), Vector2(54, 4), Vector2(68, 9), Vector2(112, 52), Vector2(106, 44), Vector2(118, 46)]:
		var oval := PackedVector2Array()
		for j in 10:
			var a := TAU * j / 10.0
			oval.append(c + Vector2(cos(a) * 7.0, sin(a) * 4.2))
		oval.append(c + Vector2(-10, 1))
		_fsheet.draw_polyline(_closed(_at(oval, at, k)), Color(ink, 0.34), 1.5, true)
	for j in 9:   # a few hatching strokes on the flank
		var p0 := Vector2(30 + j * 6.0, 30)
		_fsheet.draw_line(at + p0 * k, at + (p0 + Vector2(-5, 14)) * k, Color(ink, 0.25), 1.2, true)
	var f := UITheme.body_font()
	var y := at.y + 78.0 * k
	_text(_fsheet, UITheme.title_font(), Vector2(at.x + width * 0.46, y), "THE RAT KING", 15, Color(OUTLINE, 0.8))
	var tips := ["Tail swap: jump the sweep", "Rise, my children: kill the swarm", "Plague pools: step out of them"]
	for i in tips.size():
		_text(_fsheet, f, Vector2(at.x + width * 0.46, y + 24.0 + i * 19.0), tips[i], 13, Color(OUTLINE, 0.62))


func _draw_dfull() -> void:
	var sz := _fcave.size
	var view := Rect2(Vector2(70, 100), Vector2(sz.x * 0.6 - 90.0, sz.y - 180.0))
	var k := minf(view.size.x / _bounds.size.x, view.size.y / _bounds.size.y)
	var origin := view.get_center() - _bounds.get_center() * k
	_draw_cave(_fcave, origin, k, true)
	_text(_fcave, UITheme.body_font(), Vector2(sz.x * 0.33, sz.y - 50), "M or Esc closes", 12, Color(OUTLINE, 0.65))


## Small gold capitals with a dark outline (the room names).
func _gold_caps(ci: CanvasItem, at: Vector2, txt: String) -> void:
	var font := UITheme.title_font()
	var fs := 12
	var tw := _spaced_width(font, txt, fs, 1.5)
	var p := at + Vector2(-tw * 0.5, fs * 0.3)
	for ch in txt:
		ci.draw_string_outline(font, p, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.12, 0.06, 0.02, 0.95))
		ci.draw_string(font, p, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, GOLD)
		p.x += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 1.5


## A soft tinted glow (a few stacked translucent discs).
func _glow(ci: CanvasItem, at: Vector2, r: float, col: Color) -> void:
	for i in 5:
		ci.draw_circle(at, r * (1.0 - 0.17 * i), Color(col, 0.07))


func _room_of(m: Vector2) -> int:
	for i in dw.rooms.size():
		if (dw.rooms[i] as Rect2).grow(3.0).has_point(m):
			return i
	return 0


## A party member's arrow in their own colour (the hero's is the gold one).
func _party_arrow(ci: CanvasItem, at: Vector2, rot_y: float, s: float, col: Color) -> void:
	var f := Vector2(-sin(rot_y), -cos(rot_y))
	var r := Vector2(-f.y, f.x)
	var pts := PackedVector2Array([at + f * s * 1.3, at - f * s * 0.8 + r * s * 0.85, at - f * s * 0.35, at - f * s * 0.8 - r * s * 0.85])
	ci.draw_colored_polygon(pts, Color(0.1, 0.06, 0.03))
	var inner := PackedVector2Array()
	for q in pts:
		inner.append(at + (q - at) * 0.7)
	ci.draw_colored_polygon(inner, col.lerp(Color(0.95, 0.85, 0.5), 0.2))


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
