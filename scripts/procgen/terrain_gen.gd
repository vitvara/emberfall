class_name TerrainGen
extends RefCounted
## Stage 1 of the settlement pipeline (docs/PROCGEN.md): a heightmap from a biome and a seed, plus the
## maps the later stages need (slope, water flow), and the best village and castle sites.
##
##   var t := TerrainGen.new("hills", 7)
##   t.generate()        # noise → height curve → hydraulic + thermal erosion → slope, flow → sites
##   t.h(x, z), t.slope_at(x, z), t.village, t.castle   (local metres, origin at the map corner)

const N := 256            # default cells per side (a 512 m tile); a big map sets nx, nz
const SPACING := 2.0      # metres per cell

## Biome → noise, shape and erosion settings. "palette" names the Palettes.BIOME entry.
const BIOMES := {
	"meadow":   {"amp": 22.0,  "freq": 0.0035, "oct": 5, "ridge": 0.0,  "warp": 35.0, "curve": 1.7,
				 "drops": 30000, "erode": 0.3, "sea": -999.0, "tilt": 0.0},
	"hills":    {"amp": 55.0,  "freq": 0.0045, "oct": 6, "ridge": 0.3,  "warp": 50.0, "curve": 1.35,
				 "drops": 40000, "erode": 0.35, "sea": -999.0, "tilt": 0.0},
	"highland": {"amp": 120.0, "freq": 0.004,  "oct": 6, "ridge": 0.75, "warp": 70.0, "curve": 1.15,
				 "drops": 50000, "erode": 0.4, "sea": -999.0, "tilt": 0.0},
	"coast":    {"amp": 45.0,  "freq": 0.0045, "oct": 5, "ridge": 0.2,  "warp": 55.0, "curve": 1.4,
				 "drops": 35000, "erode": 0.35, "sea": 3.0, "tilt": 1.0},
	"autumn":   {"amp": 45.0,  "freq": 0.0045, "oct": 6, "ridge": 0.2,  "warp": 50.0, "curve": 1.4,
				 "drops": 35000, "erode": 0.35, "sea": -999.0, "tilt": 0.0},
	"mystic":   {"amp": 30.0,  "freq": 0.004,  "oct": 5, "ridge": 0.1,  "warp": 80.0, "curve": 1.6,
				 "drops": 30000, "erode": 0.3, "sea": -999.0, "tilt": 0.0},
}

var biome: String
var rseed: int
var cfg: Dictionary
var nx := N                         # cells along x
var nz := N                         # cells along z
## Optional shaper for big maps (PrologueGen): params_at(x, z) -> {"amp", "ridge", "warp", "curve"} (blended
## biome settings), shape(x, z, h) -> h (mountains, the island's coast). find_sites = false skips _sites().
var shaper: Object = null
var find_sites := true
## Optional per cell 0..1 (the shaper fills it): hard rock that thermal erosion leaves standing, so
## cliffs stay cliffs. A shaper with after_erosion(t) gets the eroded map before slope and flow.
var hard := PackedFloat32Array()
var hgt := PackedFloat32Array()     # metres, row-major [z * nx + x]
var slope := PackedFloat32Array()   # rise over run (tan of the angle)
var flow := PackedFloat32Array()    # upstream cells draining through each cell (D8)
var village := Vector2(-1, -1)      # best sites, local metres
var castle := Vector2(-1, -1)
var village_score := PackedFloat32Array()
var castle_score := PackedFloat32Array()
var timings := {}


func _init(biome_id: String, seed_: int) -> void:
	biome = biome_id
	rseed = seed_
	cfg = BIOMES[biome_id]


func generate() -> void:
	var t0 := Time.get_ticks_msec()
	_noise_heights()
	timings["noise"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	_hydraulic(int(float(cfg["drops"]) * float(nx * nz) / float(N * N)))
	_thermal(4, 0.75)
	if shaper != null and shaper.has_method("after_erosion"):
		shaper.after_erosion(self)
	timings["erosion"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	_slopes()
	_flow()
	timings["maps"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	if find_sites:
		_sites()
	timings["sites"] = Time.get_ticks_msec() - t0


func sea() -> float:
	return float(cfg["sea"])


# ---------------------------------------------------------------- sampling

func h(x: float, z: float) -> float:
	var fx := clampf(x / SPACING, 0.0, nx - 1.001)
	var fz := clampf(z / SPACING, 0.0, nz - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var u := fx - ix
	var v := fz - iz
	var i := iz * nx + ix
	return lerpf(lerpf(hgt[i], hgt[i + 1], u), lerpf(hgt[i + nx], hgt[i + nx + 1], u), v)


func slope_at(x: float, z: float) -> float:
	return slope[idx(x, z)]


## Cell index at local metres (clamped to the map).
func idx(x: float, z: float) -> int:
	return clampi(int(z / SPACING), 0, nz - 1) * nx + clampi(int(x / SPACING), 0, nx - 1)


## The map's size in metres.
func size_m() -> Vector2:
	return Vector2(nx, nz) * SPACING


# ---------------------------------------------------------------- 1. noise

func _noise_heights() -> void:
	var fbm := FastNoiseLite.new()
	fbm.seed = rseed
	fbm.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fbm.fractal_type = FastNoiseLite.FRACTAL_FBM
	fbm.fractal_octaves = int(cfg["oct"])
	fbm.frequency = float(cfg["freq"])
	var rid := FastNoiseLite.new()
	rid.seed = rseed + 101
	rid.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	rid.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	rid.fractal_octaves = int(cfg["oct"])
	rid.frequency = float(cfg["freq"]) * 0.8
	var wx := FastNoiseLite.new()
	wx.seed = rseed + 202
	wx.frequency = 0.003
	wx.fractal_octaves = 2
	var wz := FastNoiseLite.new()
	wz.seed = rseed + 303
	wz.frequency = 0.003
	wz.fractal_octaves = 2
	var amp := float(cfg["amp"])
	var ridge := float(cfg["ridge"])
	var warp := float(cfg["warp"])
	var curve := float(cfg["curve"])
	var tilt := float(cfg["tilt"])
	hgt.resize(nx * nz)
	var size := nx * SPACING
	for iz in nz:
		for ix in nx:
			var x := ix * SPACING
			var z := iz * SPACING
			if shaper != null and ix % 4 == 0:   # (blended biome settings, every 4th cell is plenty)
				var pa: Dictionary = shaper.params_at(x, z)
				amp = pa["amp"]
				ridge = pa["ridge"]
				warp = pa["warp"]
				curve = pa["curve"]
			var qx := x + wx.get_noise_2d(x, z) * warp     # domain warp
			var qz := z + wz.get_noise_2d(x, z) * warp
			var a := fbm.get_noise_2d(qx, qz) * 0.5 + 0.5
			var b := clampf(rid.get_noise_2d(qx, qz) * 0.5 + 0.5, 0.0, 1.0)
			var v := clampf(lerpf(a, b, ridge), 0.0, 1.0)
			var hh := pow(v, curve) * amp
			if tilt > 0.0:   # coast: land rises from the sea along +x, with a wobbly shoreline
				var t := (x + wz.get_noise_2d(z * 0.5, 7.0) * 60.0) / size
				hh = hh * smoothstep(0.15, 0.6, t) + lerpf(-12.0, 8.0, smoothstep(0.0, 0.55, t))
			if shaper != null:
				hh = shaper.shape(x, z, hh)
			hgt[iz * nx + ix] = hh


# ---------------------------------------------------------------- 2. erosion

## Droplet hydraulic erosion (after Hans Theobald Beyer, 2015). Heights are worked in cell units so
## the constants are scale-free.
func _hydraulic(drops: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = rseed + 999
	var hm := PackedFloat32Array()
	hm.resize(nx * nz)
	for i in nx * nz:
		hm[i] = hgt[i] / SPACING
	const INERTIA := 0.05
	const CAPACITY := 4.0
	const MIN_CAP := 0.01
	const DEPOSIT := 0.3
	const EVAPORATE := 0.02
	const GRAVITY := 4.0
	const STEPS := 40
	var erode := float(cfg["erode"])
	for _d in drops:
		var px := rng.randf_range(1.0, nx - 2.0)
		var pz := rng.randf_range(1.0, nz - 2.0)
		var dx := 0.0
		var dz := 0.0
		var speed := 1.0
		var water := 1.0
		var sed := 0.0
		for _s in STEPS:
			var ix := int(px)
			var iz := int(pz)
			var u := px - ix
			var v := pz - iz
			var i := iz * nx + ix
			var h00 := hm[i]
			var h10 := hm[i + 1]
			var h01 := hm[i + nx]
			var h11 := hm[i + nx + 1]
			var gx := (h10 - h00) * (1.0 - v) + (h11 - h01) * v
			var gz := (h01 - h00) * (1.0 - u) + (h11 - h10) * u
			var hc := h00 * (1 - u) * (1 - v) + h10 * u * (1 - v) + h01 * (1 - u) * v + h11 * u * v
			dx = dx * INERTIA - gx * (1.0 - INERTIA)
			dz = dz * INERTIA - gz * (1.0 - INERTIA)
			var l := sqrt(dx * dx + dz * dz)
			if l < 1e-6:
				break
			dx /= l
			dz /= l
			px += dx
			pz += dz
			if px < 1.0 or pz < 1.0 or px >= nx - 2.0 or pz >= nz - 2.0:
				break
			var nh := _bilerp(hm, px, pz)
			var dh := nh - hc
			var cap := maxf(-dh * speed * water * CAPACITY, MIN_CAP)
			if sed > cap or dh > 0.0:
				# Deposit: fill the pit when going uphill, otherwise drop part of the excess
				var amt := minf(dh, sed) if dh > 0.0 else (sed - cap) * DEPOSIT
				sed -= amt
				hm[i] += amt * (1 - u) * (1 - v)
				hm[i + 1] += amt * u * (1 - v)
				hm[i + nx] += amt * (1 - u) * v
				hm[i + nx + 1] += amt * u * v
			else:
				var amt := minf(minf((cap - sed) * erode, -dh), 0.25)   # (a cap stops runaway pits)
				# Spread the cut over a 3x3 patch so gullies are smooth, not single-cell scratches
				for oz in range(-1, 2):
					for ox in range(-1, 2):
						var w := 0.25 if (ox == 0 and oz == 0) else (0.125 if (ox == 0 or oz == 0) else 0.0625)
						hm[i + oz * nx + ox] -= amt * w
				sed += amt
			speed = sqrt(maxf(speed * speed + dh * -GRAVITY, 0.0))
			water *= 1.0 - EVAPORATE
	for i in nx * nz:
		hgt[i] = hm[i] * SPACING


func _bilerp(m: PackedFloat32Array, x: float, z: float) -> float:
	var ix := int(x)
	var iz := int(z)
	var u := x - ix
	var v := z - iz
	var i := iz * nx + ix
	return lerpf(lerpf(m[i], m[i + 1], u), lerpf(m[i + nx], m[i + nx + 1], u), v)


## Thermal erosion: material slides off any slope steeper than the talus angle (tan, rise/run).
func _thermal(passes: int, talus: float) -> void:
	var lim := talus * SPACING
	var has_hard := hard.size() == nx * nz
	for _p in passes:
		for iz in range(1, nz - 1):
			for ix in range(1, nx - 1):
				var i := iz * nx + ix
				var li := lim * (1.0 + 4.0 * hard[i]) if has_hard else lim
				for o in [1, -1, nx, -nx]:
					var d: float = hgt[i] - hgt[i + o]
					if d > li:
						var m := (d - li) * 0.25
						hgt[i] -= m
						hgt[i + o] += m


# ---------------------------------------------------------------- 3. slope + flow

func _slopes() -> void:
	slope.resize(nx * nz)
	for iz in nz:
		for ix in nx:
			var i := iz * nx + ix
			var gx := (hgt[iz * nx + mini(ix + 1, nx - 1)] - hgt[iz * nx + maxi(ix - 1, 0)]) / (2.0 * SPACING)
			var gz := (hgt[mini(iz + 1, nz - 1) * nx + ix] - hgt[maxi(iz - 1, 0) * nx + ix]) / (2.0 * SPACING)
			slope[i] = sqrt(gx * gx + gz * gz)


## D8 flow accumulation: visit cells high → low, pass each cell's water to its lowest neighbour.
func _flow() -> void:
	flow.resize(nx * nz)
	flow.fill(1.0)
	# High → low: pack (height, cell) into one int and sort natively (fast on million-cell maps)
	var keys := PackedInt64Array()
	keys.resize(nx * nz)
	for i in nx * nz:
		keys[i] = (int((hgt[i] + 2000.0) * 1000.0) << 21) | i
	keys.sort()
	for k in range(keys.size() - 1, -1, -1):
		var i := int(keys[k] & 0x1FFFFF)
		var ix: int = i % nx
		var iz: int = i / nx
		var best := -1
		var bh: float = hgt[i]
		for oz in range(-1, 2):
			for ox in range(-1, 2):
				var jx := ix + ox
				var jz := iz + oz
				if (ox == 0 and oz == 0) or jx < 0 or jz < 0 or jx >= nx or jz >= nz:
					continue
				var j := jz * nx + jx
				if hgt[j] < bh:
					bh = hgt[j]
					best = j
		if best >= 0:
			flow[best] += flow[i]


# ---------------------------------------------------------------- 4. sites

## Summed-area table, for O(1) box means at any radius.
func _sat(m: PackedFloat32Array) -> PackedFloat64Array:
	var s := PackedFloat64Array()
	s.resize((nx + 1) * (nz + 1))
	for iz in nz:
		var row := 0.0
		for ix in nx:
			row += m[iz * nx + ix]
			s[(iz + 1) * (nx + 1) + ix + 1] = s[iz * (nx + 1) + ix + 1] + row
	return s


func _box(s: PackedFloat64Array, ix: int, iz: int, r: int) -> float:
	var x0 := maxi(ix - r, 0)
	var z0 := maxi(iz - r, 0)
	var x1 := mini(ix + r + 1, nx)
	var z1 := mini(iz + r + 1, nz)
	var a := s[z1 * (nx + 1) + x1] - s[z0 * (nx + 1) + x1] - s[z1 * (nx + 1) + x0] + s[z0 * (nx + 1) + x0]
	return a / float((x1 - x0) * (z1 - z0))


## Village: gently sloping ground over ~40 m (not flat on purpose: grade 4-20 %), water close by, dry.
## Castle: stands out above the land within ~120 m, has a buildable top, and overlooks the village.
func _sites() -> void:
	var s_slope := _sat(slope)
	var s_h := _sat(hgt)
	var wet := PackedFloat32Array()
	wet.resize(nx * nz)
	for i in nx * nz:
		wet[i] = 1.0 if flow[i] > 400.0 else 0.0
	var s_wet := _sat(wet)
	var rv := int(40.0 / SPACING)
	var rc := int(60.0 / SPACING)
	var rt := int(12.0 / SPACING)
	var margin := int(110.0 / SPACING)   # (room for the whole village and its fields)
	var sea_y := sea()
	village_score.resize(nx * nz)
	castle_score.resize(nx * nz)
	var hmax := 0.0
	for v in hgt:
		hmax = maxf(hmax, v)
	var best_v := -1.0
	for iz in nz:
		for ix in nx:
			var i := iz * nx + ix
			village_score[i] = 0.0
			if ix < margin or iz < margin or ix >= nx - margin or iz >= nz - margin or hgt[i] < sea_y + 2.0:
				continue
			var ms := _box(s_slope, ix, iz, rv)
			var gentle := exp(-pow((ms - 0.16) / 0.07, 2.0))           # wants a hillside, not a pancake
			var cliff := 1.0 - smoothstep(0.35, 0.6, slope[i])
			var water := 0.45 + 0.55 * clampf(_box(s_wet, ix, iz, rv * 2) * 25.0, 0.0, 1.0)
			var not_peak := 1.0 - 0.6 * smoothstep(0.7, 1.0, hgt[i] / maxf(hmax, 1.0))
			var dry := 1.0 - clampf(_box(s_wet, ix, iz, 3) * 4.0, 0.0, 1.0) * 0.8   # not in the stream bed
			var sc := gentle * cliff * water * not_peak * dry
			village_score[i] = sc
			if sc > best_v:
				best_v = sc
				village = Vector2(ix, iz) * SPACING
	var best_c := -1.0
	for iz in nz:
		for ix in nx:
			var i := iz * nx + ix
			castle_score[i] = 0.0
			if ix < margin or iz < margin or ix >= nx - margin or iz >= nz - margin or hgt[i] < sea_y + 4.0:
				continue
			var prom := hgt[i] - _box(s_h, ix, iz, rc)
			var top := exp(-pow(_box(s_slope, ix, iz, rt) / 0.22, 2.0))   # a buildable top
			var d := Vector2(ix, iz).distance_to(village / SPACING) * SPACING
			var near := exp(-pow((d - 150.0) / 80.0, 2.0)) * 0.7 + 0.3 if village.x >= 0 else 1.0
			var sc := maxf(prom, 0.0) * top * near
			castle_score[i] = sc
			if sc > best_c:
				best_c = sc
				castle = Vector2(ix, iz) * SPACING
