class_name Gfx
extends RefCounted
## Graphics quality. High (the default) turns on the Forward+ extras that make the world look painted
## rather than flat: ambient occlusion in creases and under eaves, light bouncing off sunny ground (SSIL),
## and volumetric fog that the sun shines through in shafts. Low skips them for weaker GPUs.
## Chosen with --gfx=low|high, otherwise the "gfx" setting in user://client.cfg.

static var high := true
## 3D render resolution as a fraction of the window's (the UI always draws at full resolution).
## 0 = automatic: the 3D scene renders at most PIXEL_BUDGET pixels and is upscaled (MetalFX on Macs,
## FSR elsewhere), so full screen on a Retina/4K display costs about the same as a small window.
## Chosen with --scale=0.5..1, otherwise "render_scale" in user://client.cfg.
static var render_scale := 0.0
const PIXEL_BUDGET := 0.85e6    # ~1230x690 upscaled: an M1 holds 60 fps in Thornwood at this (46 at full 1600x900)
const MIN_SCALE := 0.5
static var _window: Window


static func setup(args: Dictionary) -> void:
	var cfg := ConfigFile.new()
	var saved := "high"
	var saved_scale := 0.0
	if cfg.load(MenuUI.CONFIG_PATH) == OK:
		saved = String(cfg.get_value("client", "gfx", "high"))
		saved_scale = float(cfg.get_value("client", "render_scale", 0.0))
	high = String(args.get("gfx", saved)) != "low"
	render_scale = clampf(float(args.get("scale", saved_scale)), 0.0, 1.0)
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		high = false   # (SSAO, SSIL and volumetric fog need Forward+)


## Keep the window's 3D render scale matched to its size (call once; follows resizes and full screen).
static func attach(w: Window) -> void:
	_window = w
	w.size_changed.connect(func(): _rescale())
	_rescale()


static func _rescale() -> void:
	if _window == null:
		return
	var px := float(_window.size.x) * float(_window.size.y)   # (physical pixels, Retina included)
	var s := render_scale
	if s <= 0.0:
		s = sqrt(PIXEL_BUDGET / maxf(px, 1.0))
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
	env.ssao_enabled = high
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
