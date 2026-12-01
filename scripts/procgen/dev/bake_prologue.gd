extends SceneTree
## Bake the prologue's open world (PrologueGen) for the game and the realm server:
##   assets/world/prologue/height.res   Image FORMAT_RF, nx × nz, SPACING metres, local grid at layout.origin
##   assets/world/prologue/layout.res   Resource with meta "layout" (PrologueGen.layout(), hub-local)
## plus a top-down proof map, art/out/prologue_map.png (palette colours only; leg times written on it).
##   Godot --headless --path . --script res://scripts/procgen/dev/bake_prologue.gd -- [--seed=11] [--nosave] [--out=<dir>]

const DIR := "res://assets/world/prologue/"

var g: PrologueGen


func _init() -> void:
	var sd := 11
	var save := true
	var out := ProjectSettings.globalize_path("res://art/out")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			sd = int(a.substr(7))
		elif a == "--nosave":
			save = false
		elif a.begins_with("--out="):
			out = a.substr(6)
	var t0 := Time.get_ticks_msec()
	g = PrologueGen.new(sd)
	g.generate()
	if save:
		g.ground()
		g.plant()
	print("prologue seed %d generated in %.1f s: %s" % [sd, (Time.get_ticks_msec() - t0) / 1000.0, str(g.timings)])
	print("  trees: %d" % g.trees.size())
	var ok := true
	for l in g.legs:
		var m := float(l["min"])
		var want: bool = l["to"] == "causeway" or (m >= 2.0 and m <= 4.0)
		ok = ok and want
		print("  leg %s → %s: %.0f m of road, %.1f min walk %s" % [l["from"], l["to"], l["m"], m, "" if want else "  <-- OUT OF 2-4 MIN"])
	print("  huts %d, lookouts %d, mountains %d, roads %d, rivers %d (%s m), fords %d, bridges %d" % [g.huts.size(), g.lookouts.size(),
		g.mountains.size(), g.trunk.roads.size(), g.rivers.size(),
		str(g.rivers.map(func(r): return "%s %d" % [r["kind"], (r["pts"] as PackedVector2Array).size() * 2])), g.fords.size(), g.bridges.size()])
	var bad_water := g.river_errors()   # (rule, docs/PROCGEN.md §3: water never flows uphill)
	for e in bad_water:
		printerr("  WATER FLOWS UP: " + e)
	if not bad_water.is_empty():
		printerr("prologue: %d river level errors, nothing saved" % bad_water.size())
		quit(1)
		return
	for r in g.rivers:
		if r.has("parent"):
			var ys: PackedFloat32Array = r["y"]
			print("  branch %s off river %d (points %d to %d): %d m, water %.2f -> %.2f m" % [r.get("brook", r["kind"]),
				r["parent"], r["from_k"], r["to_k"], (r["pts"] as PackedVector2Array).size() * 2, ys[0], ys[ys.size() - 1]])
	for lk in g.lookouts:
		print("  lookout on mountain %d at %s, %.0f m up" % [lk["mountain"], str(lk["at"]), lk["y"]])
	var img := _map()
	var bad := _off_palette(img)
	print("  map off-palette pixels: %d" % bad)
	DirAccess.make_dir_recursive_absolute(out)
	img.save_png(out.path_join("prologue_map.png"))
	print("  saved %s" % out.path_join("prologue_map.png"))
	if save:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
		var himg := Image.create_from_data(g.t.nx, g.t.nz, false, Image.FORMAT_RF, g.t.hgt.to_byte_array())
		ResourceSaver.save(himg, DIR + "height.res", ResourceSaver.FLAG_COMPRESS)
		var cimg := Image.create_from_data(g.t.nx, g.t.nz, false, Image.FORMAT_RF, g.control.to_byte_array())
		ResourceSaver.save(cimg, DIR + "control.res", ResourceSaver.FLAG_COMPRESS)
		var gimg := Image.create_from_data(g.t.nx, g.t.nz, false, Image.FORMAT_RG8, g.cover)
		ResourceSaver.save(gimg, DIR + "cover.res", ResourceSaver.FLAG_COMPRESS)
		var lr := Resource.new()
		lr.set_meta("layout", g.layout())
		ResourceSaver.save(lr, DIR + "layout.res", ResourceSaver.FLAG_COMPRESS)
		print("  baked %sheight.res and layout.res%s" % [DIR, "" if ok else " (legs out of range: tune VILLAGES legs or WIND)"])
	quit()


# ------------------------------------------------------------------ the proof map

func _map() -> Image:
	var t := g.t
	var img := Image.create_empty(t.nx, t.nz, false, Image.FORMAT_RGB8)
	var light := Vector3(-1.0, 1.4, -1.0).normalized()
	var pals := {}
	for b in Palettes.BIOME:
		pals[b] = Palettes.biome(b)
	var bcache := {}
	for iz in t.nz:
		for ix in t.nx:
			var i := iz * t.nx + ix
			var h := t.hgt[i]
			var key := Vector2i(ix / 4, iz / 4)
			if not bcache.has(key):
				bcache[key] = g.biome_at(g.hub(Vector2(ix, iz) * TerrainGen.SPACING))
			var pal: Dictionary = pals[bcache[key]]
			var c: Color
			if h < PrologueGen.SEA_Y:
				var sea: Dictionary = pals["hills"]
				c = sea["water"][0] if h < PrologueGen.SEA_Y - 3.0 else sea["water"][1]
			else:
				var hx := t.hgt[iz * t.nx + mini(ix + 1, t.nx - 1)] - t.hgt[iz * t.nx + maxi(ix - 1, 0)]
				var hz := t.hgt[mini(iz + 1, t.nz - 1) * t.nx + ix] - t.hgt[maxi(iz - 1, 0) * t.nx + ix]
				var nrm := Vector3(-hx, 4.0, -hz).normalized()
				var tone := clampi(int(clampf((nrm.dot(light) - 0.35) / 0.6, 0.0, 1.0) * 3.0 + 0.5), 0, 3)
				var ramp := "grass"
				if t.slope[i] > 0.65:
					ramp = "rock"
				elif h < 1.0:
					ramp = "water"
					tone = 2 + (tone >> 1)
				elif t.flow[i] > 1500.0:
					ramp = "water"
					tone = 1
				c = pal[ramp][tone]
				# contour every 25 m (mountains read as mountains)
				var band := floori(h / 25.0)
				if ix > 0 and floori(t.hgt[i - 1] / 25.0) != band or iz > 0 and floori(t.hgt[i - t.nx] / 25.0) != band:
					c = pal["rock"][0]
				if g.edge[i] < 0.0:
					c = pal["soil"][3]
				var wt := _wet(ix, iz)
				if wt > 0:
					c = pals["hills"]["water"][0 if wt == 2 else 1]
			img.set_pixel(ix, iz, c)
	# Buildings and huts (roof colours of their settlement), villages ringed
	for k in g.vgens.size():
		var vg: VillageGen = g.vgens[k]
		var cp := Palettes.city(String(PrologueGen.VILLAGES[k]["city"]))
		for b in vg.buildings:
			_rect(img, b["at"], b.get("ax", Vector2.RIGHT), b.get("az", Vector2.DOWN), float(b["w"]), float(b["d"]), cp["plaster"][3])
		_ring(img, vg.centre, VillageGen.R, cp["accent"][0])
	for b in g.huts:
		var cp := Palettes.city(String(b["city"]))
		_rect(img, g.local(b["at"]), b.get("ax", Vector2.RIGHT), b.get("az", Vector2.DOWN), float(b["w"]) + 2.0,
			float(b["d"]) + 2.0, cp["accent"][0])
	var stone: Color = Palettes.city("castle")["stone"][3]
	for br in g.bridges:
		var a := g.local(br["a"])
		var b := g.local(br["b"])
		var d := (b - a).normalized()
		_rect(img, (a + b) * 0.5, d, d.orthogonal(), a.distance_to(b), float(br["hw"]) * 2.0 + 2.0, stone)
	for f in g.fords:
		_ring(img, g.local(f["at"]), 6.0, stone)
	for lk in g.lookouts:
		var p := g.local(lk["at"])
		_ring(img, p, 9.0, Palettes.city("castle")["accent"][0])
		_ring(img, p, 5.0, Palettes.city("castle")["accent"][0])
	# Leg times at each road's middle ("2.6" = minutes)
	var ink: Color = Palettes.city("castle")["accent"][0]
	var shade: Color = Palettes.city("castle")["accent"][3]
	for r in g.trunk.roads:
		if not r.has("leg"):
			continue
		var pts: PackedVector2Array = r["pts"]
		var p := pts[pts.size() / 2] / TerrainGen.SPACING
		_text(img, "%.1f" % float(g.legs[int(r["leg"])]["min"]), Vector2i(p) + Vector2i(14, -10), ink, shade)
	return img


var _wet_mask := PackedByteArray()


## Under a river's water (rasterised once): 0 dry, 1 shallow, 2 deep.
func _wet(ix: int, iz: int) -> int:
	if _wet_mask.is_empty():
		_wet_mask.resize(g.t.nx * g.t.nz)
		for r in g.rivers:
			var pts: PackedVector2Array = r["pts"]
			for k in pts.size():
				var q := g.local(pts[k]) / TerrainGen.SPACING
				var rr := int(ceilf(float(r["hw"][k]) / TerrainGen.SPACING))
				for dz in range(-rr, rr + 1):
					for dx in range(-rr, rr + 1):
						if Vector2(dx, dz).length() <= rr:
							var x := int(q.x) + dx
							var z := int(q.y) + dz
							if x >= 0 and z >= 0 and x < g.t.nx and z < g.t.nz:
								_wet_mask[z * g.t.nx + x] = 2 if r["kind"] == "deep" else 1
	return _wet_mask[iz * g.t.nx + ix]


func _rect(img: Image, at: Vector2, ax: Vector2, az: Vector2, w: float, d: float, c: Color) -> void:
	var sp := TerrainGen.SPACING
	var r := maxf(w, d)
	for oz in range(int(-r / sp) - 1, int(r / sp) + 2):
		for ox in range(int(-r / sp) - 1, int(r / sp) + 2):
			var q := at + Vector2(ox, oz) * sp
			var rel := q - at
			if absf(rel.dot(ax)) <= w * 0.5 and absf(rel.dot(az)) <= d * 0.5:
				var px := Vector2i(q / sp)
				if px.x >= 0 and px.y >= 0 and px.x < img.get_width() and px.y < img.get_height():
					img.set_pixelv(px, c)


func _ring(img: Image, c: Vector2, r: float, col: Color) -> void:
	var n := int(r * 2.0)
	for k in n:
		var q := (c + Vector2.from_angle(TAU * k / n) * r) / TerrainGen.SPACING
		var px := Vector2i(q)
		if px.x >= 0 and px.y >= 0 and px.x < img.get_width() and px.y < img.get_height():
			img.set_pixelv(px, col)


## A 3×5 pixel font for digits and the point, scaled ×3 with a dark outline.
const FONT := {"0": "111101101101111", "1": "010110010010111", "2": "111001111100111", "3": "111001111001111",
	"4": "101101111001001", "5": "111100111001111", "6": "111100111101111", "7": "111001010010010",
	"8": "111101111101111", "9": "111101111001111", ".": "000000000000010"}


func _text(img: Image, s: String, at: Vector2i, ink: Color, shade: Color) -> void:
	const S := 3
	for pass_k in 2:
		var x := at.x
		for ch in s:
			var bits: String = FONT.get(ch, "000000000000000")
			for row in 5:
				for col in 3:
					if bits[row * 3 + col] != "1":
						continue
					for dy in S:
						for dx in S:
							var p := Vector2i(x + col * S + dx, at.y + row * S + dy)
							if pass_k == 0:
								for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
									var q: Vector2i = p + o
									if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
										img.set_pixelv(q, shade)
							elif p.x >= 0 and p.y >= 0 and p.x < img.get_width() and p.y < img.get_height():
								img.set_pixelv(p, ink)
			x += 4 * S


func _off_palette(img: Image) -> int:
	var ok := {}
	for b in Palettes.BIOME:
		for c in Palettes.all_colors(Palettes.biome(b)):
			ok[(c as Color).to_rgba32() | 0xFF] = true
	for b in Palettes.CITY:
		for c in Palettes.all_colors(Palettes.city(b)):
			ok[(c as Color).to_rgba32() | 0xFF] = true
	var bad := 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			if not ok.has(img.get_pixel(x, y).to_rgba32() | 0xFF):
				bad += 1
	return bad
