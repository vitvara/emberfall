class_name Gfx
extends RefCounted
## Graphics quality. High (the default) turns on the Forward+ extras that make the world look painted
## rather than flat: ambient occlusion in creases and under eaves, light bouncing off sunny ground (SSIL),
## and volumetric fog that the sun shines through in shafts. Low skips them for weaker GPUs.
## Chosen with --gfx=low|high, otherwise the "gfx" setting in user://client.cfg.

static var high := true


static func setup(args: Dictionary) -> void:
	var cfg := ConfigFile.new()
	var saved := "high"
	if cfg.load(MenuUI.CONFIG_PATH) == OK:
		saved = String(cfg.get_value("client", "gfx", "high"))
	high = String(args.get("gfx", saved)) != "low"
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		high = false   # (SSAO, SSIL and volumetric fog need Forward+)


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
