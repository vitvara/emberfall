extends SceneTree
## Proof 1 (docs/PROCGEN.md): terrain for each biome, with village and castle sites, drawn top-down
## using ONLY the biome's palette (shading picks ramp tones with an ordered dither).
##   Godot --headless --path . --script res://scripts/procgen/dev/terrain_proof.gd -- --out=<dir> [--seed=7]

const TerrainGenS := preload("res://scripts/procgen/terrain_gen.gd")
const PalettesS := preload("res://scripts/procgen/palettes.gd")
const PX := 2   # image pixels per terrain cell
const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]


func _init() -> void:
	var out := "res://art/out"
	var sd := 7
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--seed="):
			sd = int(a.substr(7))
		elif a.begins_with("--biome="):
			only = a.substr(8)
	var biomes := ["meadow", "hills", "highland", "coast"] if only == "" else [only]
	var tile := TerrainGenS.N * PX
	var strip := 28
	var sheet := Image.create_empty(tile * 2, (tile + strip) * 2, false, Image.FORMAT_RGB8)
	for k in biomes.size():
		var b: String = biomes[k]
		var t := TerrainGenS.new(b, sd)
		t.generate()
		var pal := PalettesS.biome(b)
		var img := _render(t, pal)
		var bad := _check(img, pal)
		var hmin := 1e9
		var hmax := -1e9
		for v in t.hgt:
			hmin = minf(hmin, v)
			hmax = maxf(hmax, v)
		print("%s seed %d: %s  h %.1f..%.1f m  village %s (slope %.2f)  castle %s (h %.1f)  off-palette px %d" % [
			b, sd, str(t.timings), hmin, hmax, str(t.village), t.slope_at(t.village.x, t.village.y),
			str(t.castle), t.h(t.castle.x, t.castle.y), bad])
		img.save_png(out.path_join("proof1_%s.png" % b))
		sheet.blit_rect(img, Rect2i(0, 0, img.get_width(), img.get_height()),
			Vector2i((k % 2) * tile, (k / 2) * (tile + strip)))
	sheet.save_png(out.path_join("proof1_terrain.png"))
	quit()


func _render(t: TerrainGenS, pal: Dictionary) -> Image:
	var n := TerrainGenS.N
	var sp := TerrainGenS.SPACING
	var img := Image.create_empty(n * PX, n * PX + 28, false, Image.FORMAT_RGB8)
	var light := Vector3(-1.0, 1.3, -1.0).normalized()
	var forest := FastNoiseLite.new()
	forest.seed = t.rseed + 55
	forest.frequency = 0.012
	var hmax := 0.0
	for v in t.hgt:
		hmax = maxf(hmax, v)
	var step := 10.0 if hmax > 80.0 else 5.0
	var sea := t.sea()
	for iz in n:
		for ix in n:
			var i := iz * n + ix
			var hh: float = t.hgt[i]
			var gx := (t.hgt[iz * n + mini(ix + 1, n - 1)] - t.hgt[iz * n + maxi(ix - 1, 0)]) / (2.0 * sp)
			var gz := (t.hgt[mini(iz + 1, n - 1) * n + ix] - t.hgt[maxi(iz - 1, 0) * n + ix]) / (2.0 * sp)
			var nrm := Vector3(-gx, 1.0, -gz).normalized()
			var tone := clampf((nrm.dot(light) - 0.3) / 0.62, 0.0, 1.0) * 3.0
			var s: float = t.slope[i]
			var contour := false
			if ix < n - 1 and iz < n - 1 and s < 0.45:
				contour = floorf(hh / step) != floorf(t.hgt[i + 1] / step) \
					or floorf(hh / step) != floorf(t.hgt[i + n] / step)
			for py in PX:
				for px in PX:
					var X := ix * PX + px
					var Y := iz * PX + py
					var d: float = (BAYER[(Y % 4) * 4 + (X % 4)] + 0.5) / 16.0
					var ramp: Array
					var ti := clampi(int(tone + d - 0.5), 0, 3)
					if hh < sea:
						ramp = pal["water"]
						ti = 0 if hh < sea - 2.5 + d * 1.5 else 1
					elif hh < sea + 1.0:
						ramp = pal["water"]
						ti = 2 if tone + d < 2.0 else 3
					elif t.flow[i] > 900.0 and s < 0.5:
						ramp = pal["water"]
						ti = 1
					elif s > 0.55 + d * 0.2:
						ramp = pal["rock"]
					elif t.biome == "highland" and hh > hmax * (0.82 + 0.06 * d):
						ramp = pal["accent"]
						ti = 2   # snow
					elif forest.get_noise_2d(ix * sp, iz * sp) > 0.18 + d * 0.12 and s < 0.5:
						ramp = pal["foliage"]
					elif s > 0.32 + d * 0.15:
						ramp = pal["soil"]
					else:
						ramp = pal["grass"]
					if contour and ti > 0 and hh >= sea + 1.0:
						ti = 0
					img.set_pixel(X, Y, ramp[ti])
	_ring(img, t.village, 40.0, pal["accent"][2], true)
	_ring(img, t.castle, 22.0, pal["accent"][1], false)
	# The palette strip under the map: every colour of the palette, nothing else
	var cols := PalettesS.all_colors(pal)
	var w := float(n * PX) / cols.size()
	for c in cols.size():
		img.fill_rect(Rect2i(int(c * w), n * PX + 4, int(w) - 2, 20), cols[c])
	return img


func _ring(img: Image, at: Vector2, r_m: float, c: Color, dashed: bool) -> void:
	if at.x < 0:
		return
	var cx := at.x / TerrainGenS.SPACING * PX
	var cy := at.y / TerrainGenS.SPACING * PX
	var r := r_m / TerrainGenS.SPACING * PX
	for k in 720:
		if dashed and (k / 20) % 2 == 1:
			continue
		var a := TAU * k / 720.0
		for th in 3:
			var x := int(cx + cos(a) * (r + th))
			var y := int(cy + sin(a) * (r + th))
			if x >= 0 and y >= 0 and x < img.get_width() and y < TerrainGenS.N * PX:
				img.set_pixel(x, y, c)
	img.fill_rect(Rect2i(int(cx) - 3, int(cy) - 3, 7, 7), c)


## Pixels whose colour is not in the palette (should be 0).
func _check(img: Image, pal: Dictionary) -> int:
	var ok := {}
	for c in PalettesS.all_colors(pal):
		ok[(c as Color).to_rgba32()] = true
	var bad := 0
	for y in TerrainGenS.N * PX:
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if not ok.has(Color(c.r, c.g, c.b, 1.0).to_rgba32()):
				bad += 1
	return bad
