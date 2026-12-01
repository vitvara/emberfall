class_name NpcHeat
extends RefCounted
## Dev: the people heat map of a village (art/out/npc_<village>.png) and its numbers. PrologueWorld calls it
## when run with the environment variable NPC_DUMP=1 (every static spot, plus 15 simulated minutes of walkers).
## Hot = where people are over time: standers count as they are, a walker counts as the time it spends there.

const PX := 6
const R := 75.0
const SIGMA := 4.5


static func render(v: Dictionary, statics: Array, sims: Strollers) -> void:
	var c: Vector2 = v["centre"]
	var n := int(R * 2 * PX)
	var f := PackedFloat32Array()
	f.resize(n * n)
	var pts: Array = []   # [Vector2, weight]
	for p in statics:
		pts.append([p, 1.0])
	var steps := 1800
	var samples := {}
	for i in sims.walkers.size():
		samples[i] = []
	for k in steps:
		sims.step(0.5)
		if k % 2 == 0:
			for i in sims.walkers.size():
				samples[i].append(sims.walkers[i]["pos"])
	for i in samples:
		for q in samples[i]:
			pts.append([q, 1.0 / maxf(samples[i].size(), 1)])
	var total := 0.0
	for e in pts:
		total += float(e[1])
		var p: Vector2 = e[0]
		var x := int((p.x - c.x + R) * PX)
		var y := int((p.y - c.y + R) * PX)
		if x >= 0 and y >= 0 and x < n and y < n:
			f[y * n + x] += float(e[1])
	var blur := _blur(f, n)
	var sorted := blur.duplicate()
	sorted.sort()
	var mx: float = maxf(sorted[int(sorted.size() * 0.995)], 0.0001)
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			img.set_pixel(x, y, _ramp(blur[y * n + x] / mx))
	for b in v["buildings"]:   # (footprints as dark outlines)
		var at: Vector2 = b["at"]
		var yaw := float(b.get("yaw", 0.0))
		var hw := float(b["w"]) * 0.5
		var hd := float(b["d"]) * 0.5
		for t in 200:
			var u := t / 200.0
			for e in [Vector2(-hw + 2 * hw * u, -hd), Vector2(-hw + 2 * hw * u, hd), Vector2(-hw, -hd + 2 * hd * u), Vector2(hw, -hd + 2 * hd * u)]:
				var w: Vector2 = at + (e as Vector2).rotated(-yaw) - c
				var px := int((w.x + R) * PX)
				var py := int((w.y + R) * PX)
				if px >= 0 and py >= 0 and px < n and py < n:
					img.set_pixel(px, py, Color(0.05, 0.05, 0.05))
	img.save_png("%s/npc_%s.png" % [ProjectSettings.globalize_path("res://art/out"), String(v["id"])])
	# numbers: people per 1000 m² by ring, and how much of the village has someone in it
	var rings := [[0.0, 10.0], [10.0, 25.0], [25.0, 45.0], [45.0, 70.0]]
	var line := "[npcheat] %s: %.0f people-equivalents | per 1000 m2 by ring" % [v["name"], total]
	for r in rings:
		var w := 0.0
		for e in pts:
			var d := (e[0] as Vector2).distance_to(c)
			if d >= r[0] and d < r[1]:
				w += float(e[1])
		var area: float = PI * (float(r[1]) * float(r[1]) - float(r[0]) * float(r[0]))
		line += "  %d-%d m: %.2f" % [r[0], r[1], w / area * 1000.0]
	print(line)
	var cell := 14.0
	var active := 0
	var cells := 0
	var empty: Array = []
	for ix in range(-5, 5):
		for iz in range(-5, 5):
			var cc := Vector2((ix + 0.5) * cell, (iz + 0.5) * cell)
			if cc.length() > 70.0:
				continue
			var mp: Vector2 = c + cc
			var blocked := not PrologueData.walkable(mp.x, mp.y)
			for b in v["buildings"]:
				var rel: Vector2 = (mp - (b["at"] as Vector2)).rotated(float(b.get("yaw", 0.0)))
				if absf(rel.x) < float(b["w"]) * 0.5 + 1.0 and absf(rel.y) < float(b["d"]) * 0.5 + 1.0:
					blocked = true
			if blocked:
				continue   # (the cell's middle is inside a house or in water)
			cells += 1
			var w := 0.0
			for e in pts:
				var q: Vector2 = (e[0] as Vector2) - c
				if absf(q.x - cc.x) < cell * 0.5 and absf(q.y - cc.y) < cell * 0.5:
					w += float(e[1])
			if w >= 0.04:
				active += 1
			else:
				empty.append("(%d,%d)" % [cc.x, cc.y])
	print("[npcheat] %s: %d of %d open 14 m cells have people; empty: %s" % [v["name"], active, cells, " ".join(PackedStringArray(empty))])


static func _blur(f: PackedFloat32Array, n: int) -> PackedFloat32Array:
	var r := int(SIGMA * PX / 1.7)
	var a := f.duplicate()
	for pass_i in 3:
		var t := a.duplicate()
		for y in n:
			var acc := 0.0
			for x in range(-r, n + r):
				if x + r < n and x + r >= 0:
					acc += a[y * n + x + r]
				if x - r - 1 >= 0 and x - r - 1 < n:
					acc -= a[y * n + x - r - 1]
				if x >= 0 and x < n:
					t[y * n + x] = acc / (2 * r + 1)
		var u := t.duplicate()
		for x in n:
			var acc := 0.0
			for y in range(-r, n + r):
				if y + r < n and y + r >= 0:
					acc += t[(y + r) * n + x]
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
