class_name Gfx
extends RefCounted
## Graphics quality: Low, Medium or High (Esc menu "Graphics", --gfx=low|medium|high, "gfx" in
## user://client.cfg). High (the default) is the full look: ambient occlusion in creases and under eaves,
## volumetric fog the sun shines through in shafts, SMAA, a 4096 sun shadow map. Medium keeps the fog
## (it is the look's mood) but drops ambient occlusion, uses FXAA, a 2048 shadow map, no terrain shadows and
## renders fewer pixels. Low also drops the volumetric fog and thins the grass (on the next load).
## Measured in Millbrook on an M1 (--bench): High ~21 ms a frame; see docs/TASKS.md "Performance".

enum { LOW, MEDIUM, HIGH }
const NAMES := ["low", "medium", "high"]
static var level := HIGH
static var high := true       # volumetric fog and full grass (Medium and High)
static var ssao := true       # ambient occlusion (High)
## 3D render resolution as a fraction of the window's (the UI always draws at full resolution).
## 0 = automatic: the 3D scene renders at most the level's pixel budget and is upscaled (MetalFX on Macs,
## FSR elsewhere), so full screen on a Retina/4K display costs about the same as a small window.
## Chosen with --scale=0.5..1, otherwise "render_scale" in user://client.cfg.
static var render_scale := 0.0
const PIXEL_BUDGET := [0.5e6, 0.65e6, 0.85e6]   # per level (High ~1230x690 upscaled)
const MIN_SCALE := 0.5
static var _window: Window


static func setup(args: Dictionary) -> void:
	var cfg := ConfigFile.new()
	var saved := "high"
	var saved_scale := 0.0
	if cfg.load(MenuUI.CONFIG_PATH) == OK:
		saved = String(cfg.get_value("client", "gfx", "high"))
		saved_scale = float(cfg.get_value("client", "render_scale", 0.0))
	render_scale = clampf(float(args.get("scale", saved_scale)), 0.0, 1.0)
	var g := String(args.get("gfx", saved))
	_set_level(NAMES.find(g) if NAMES.has(g) else HIGH)


static func _set_level(l: int) -> void:
	level = l
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		level = LOW   # (SSAO and volumetric fog need Forward+)
	high = level >= MEDIUM
	ssao = level == HIGH


## Switch the quality now (menu): save it, re-apply the scale, anti-aliasing, shadows and every world
## environment in the tree. (Grass density follows on the next load.)
static func set_level(l: int, tree: SceneTree) -> void:
	_set_level(l)
	var cfg := ConfigFile.new()
	cfg.load(MenuUI.CONFIG_PATH)
	cfg.set_value("client", "gfx", NAMES[level])
	cfg.save(MenuUI.CONFIG_PATH)
	_rescale()
	_apply_render()
	for we in tree.root.find_children("*", "WorldEnvironment", true, false):
		var env := (we as WorldEnvironment).environment
		if env != null:
			var dens := env.volumetric_fog_density
			apply(env)
			env.volumetric_fog_density = dens   # (the world re-grades the fog; keep what it set)
	for t in tree.root.find_children("Terrain3D", "", true, false):
		terrain_shadows(t)
	for h in tree.root.find_children("*", "HubWorld", true, false):
		var hw := h as HubWorld
		if hw._env != null:
			apply(hw._env)
			hw._day_w = -1.0e9   # (re-grade the sky and fog next frame)


## The terrain casts shadows only on High (the sun's shadows reach 45 m: a nearby slope, ~0.5 ms).
static func terrain_shadows(t: Node) -> void:
	t.set("cast_shadows", RenderingServer.SHADOW_CASTING_SETTING_ON if level == HIGH else RenderingServer.SHADOW_CASTING_SETTING_OFF)


## Keep the window's 3D render scale matched to its size (call once; follows resizes and full screen).
static func attach(w: Window) -> void:
	_window = w
	w.size_changed.connect(func(): _rescale())
	_rescale()
	_apply_render()


static func _apply_render() -> void:
	if _window == null:
		return
	_window.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if level == HIGH else Viewport.SCREEN_SPACE_AA_FXAA
	RenderingServer.directional_shadow_atlas_set_size(4096 if level == HIGH else 2048, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW if level != LOW
		else RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW)


static func _rescale() -> void:
	if _window == null:
		return
	var px := float(_window.size.x) * float(_window.size.y)   # (physical pixels, Retina included)
	var s := render_scale
	if s <= 0.0:
		s = sqrt(float(PIXEL_BUDGET[level]) / maxf(px, 1.0))
	s = clampf(s, MIN_SCALE, 1.0)
	if s > 0.97:
		_window.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		_window.scaling_3d_scale = 1.0
		return
	var metal := RenderingServer.get_current_rendering_driver_name() == "metal"
	_window.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_SPATIAL if metal else Viewport.SCALING_3D_MODE_FSR
	_window.scaling_3d_scale = s


## Turn the high-quality effects on an environment on or off (scenes tune the fog's colour and density).
static func apply(env: Environment) -> void:
	env.ssao_enabled = ssao
	env.ssil_enabled = false   # (light bounce: ~5 fps on an M1 for a subtle gain)
	env.volumetric_fog_enabled = high
	if not high:
		return
	env.ssao_radius = 1.4
	env.ssao_intensity = 2.4
	env.ssao_power = 1.7
	env.ssao_detail = 0.6
	env.ssao_horizon = 0.06
	env.ssao_light_affect = 0.2   # a little even in sunlight: dark contact lines, like painted textures
	env.ssao_ao_channel_affect = 1.0
	env.ssil_radius = 5.0
	env.ssil_intensity = 0.9
	env.ssil_sharpness = 0.98
	env.volumetric_fog_density = 0.0
	env.volumetric_fog_anisotropy = 0.7   # bright looking toward the sun: shafts through the canopy
	env.volumetric_fog_length = 64.0
	env.volumetric_fog_detail_spread = 1.6
	env.volumetric_fog_ambient_inject = 0.25
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
