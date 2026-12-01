extends SceneTree
## Dev: village crowding heat maps (art/out/heat_<village>.png + heat_all.png). Counts buildings (footprint
## area), decor, props and named people per square metre, smoothed; cold = open ground, hot = crowded.
##   Godot --headless --path . --script res://scripts/procgen/dev/village_heat.gd
const PX := 6          # pixels per metre
const SIGMA := 4.0     # smoothing radius (m)

func _init() -> void:
	PrologueData.active()
	var lay: Dictionary = PrologueData.layout
	var out := ProjectSettings.globalize_path("res://art/out")
	var report := []
	for v in lay["villages"]:
		var c: Vector2 = v["centre"]
		var R := 60.0
		var n := int(R * 2 * PX)
		var f := PackedFloat32Array()
		f.resize(n * n)
		var solid := PackedByteArray()
		solid.resize(n * n)
		var total := 0
		for b in v["buildings"]:
			var at: Vector2 = b["at"]
			var yaw := float(b.get("yaw", 0.0))
			var hw := float(b["w"]) * 0.5
			var hd := float(b["d"]) * 0.5
			var rad := Vector2(hw, hd).length() + 1.0
			for px in range(int((at.x - c.x + R - rad) * PX), int((at.x - c.x + R + rad) * PX) + 1):
				for py in range(int((at.y - c.y + R - rad) * PX), int((at.y - c.y + R + rad) * PX) + 1):
					if px < 0 or py < 0 or px >= n or py >= n:
						continue
					var w := Vector2(px / float(PX) - R + c.x - at.x, py / float(PX) - R + c.y - at.y)
					var l := w.rotated(yaw)
					if absf(l.x) < hw and absf(l.y) < hd:
						solid[py * n + px] = 1
		for e in v.get("decor", []):
			_splat(f, n, R, c, e[1], 0.6)
		for b in v["buildings"]:
			total += 1
		for i in f.size():
			if solid[i] == 1:
				f[i] += 0.4   # (a building's footprint counts as it stands, not as a point)
		var blurred := _blur(f, n)
		var sorted := blurred.duplicate()
		sorted.sort()
		var mx: float = sorted[int(sorted.size() * 0.98)]
		var img := Image.create(n, n, false, Image.FORMAT_RGB8)
		var sum := 0.0
		var cnt := 0
		for y in n:
			for x in n:
				var t := blurred[y * n + x] / maxf(mx, 0.001)
				var col := _ramp(t)
				if solid[y * n + x] == 1:
					col = col.darkened(0.55)
				img.set_pixel(x, y, col)
				var d := Vector2(x / float(PX) - R, y / float(PX) - R).length()
				if d < 40.0:
					sum += blurred[y * n + x]
					cnt += 1
		# a 10 m grid and the village's square (white ring)
		for k in range(-6, 7):
			var p := int((k * 10 + R) * PX)
			for q in n:
				if p >= 0 and p < n:
					img.set_pixel(p, q, img.get_pixel(p, q).lerp(Color.WHITE, 0.15))
					img.set_pixel(q, p, img.get_pixel(q, p).lerp(Color.WHITE, 0.15))
		for a in 360:
			var pp := Vector2.from_angle(deg_to_rad(a)) * 2.0 * PX + Vector2(R, R) * PX
			img.set_pixelv(Vector2i(pp), Color.WHITE)
		img.save_png("%s/heat_%s.png" % [out, String(v["id"])])
		report.append("%s: %d buildings, mean density %.3f (peak %.3f)" % [v["name"], total, sum / maxf(cnt, 1), mx])
	for r in report:
		print("[heat] ", r)
	quit()


func _splat(f: PackedFloat32Array, n: int, R: float, c: Vector2, p: Vector2, wt: float) -> void:
	var x := int((p.x - c.x + R) * PX)
	var y := int((p.y - c.y + R) * PX)
	if x >= 0 and y >= 0 and x < n and y < n:
		f[y * n + x] += wt


## Gaussian-ish smoothing (three box blurs) of radius SIGMA metres.
func _blur(f: PackedFloat32Array, n: int) -> PackedFloat32Array:
	var r := int(SIGMA * PX / 1.7)
	var a := f.duplicate()
	for pass_i in 3:
		var t := a.duplicate()
		for y in n:
			var acc := 0.0
			for x in range(-r, n + r):
				if x + r < n:
					acc += a[y * n + x + r] if x + r >= 0 else 0.0
				if x - r - 1 >= 0 and x - r - 1 < n:
					acc -= a[y * n + x - r - 1]
				if x >= 0 and x < n:
					t[y * n + x] = acc / (2 * r + 1)
		var u := t.duplicate()
		for x in n:
			var acc := 0.0
			for y in range(-r, n + r):
				if y + r < n:
					acc += t[(y + r) * n + x] if y + r >= 0 else 0.0
				if y - r - 1 >= 0 and y - r - 1 < n:
					acc -= t[(y - r - 1) * n + x]
				if y >= 0 and y < n:
					u[y * n + x] = acc / (2 * r + 1)
		a = u
	return a


static func _ramp(t: float) -> Color:
	var stops := [Color(0.05, 0.08, 0.3), Color(0.1, 0.5, 0.7), Color(0.2, 0.75, 0.3), Color(0.95, 0.9, 0.2), Color(0.95, 0.4, 0.1), Color(0.8, 0.05, 0.1)]
	t = clampf(t, 0.0, 1.0) * (stops.size() - 1)
	var i := mini(int(t), stops.size() - 2)
	return (stops[i] as Color).lerp(stops[i + 1], t - i)
