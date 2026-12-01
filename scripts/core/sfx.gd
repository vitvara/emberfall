extends Node
## Sound foundation (autoload "Sfx"). Sfx.play("name") is non-positional (UI bus); Sfx.play("name", pos_or_node3d)
## is 3D positional (SFX bus). Names resolve to a generated stream (register_generated) or, if absent,
## res://assets/sfx/<name>.ogg|.wav. A small player pool is reused. Volumes (master/music/sfx, 0..1) live in
## client.cfg ([client] vol_master/vol_music/vol_sfx) and are applied at startup. Headless: does nothing.

const CONFIG_PATH := "user://client.cfg"
const POOL := 12
const BUS_FOR := {"master": "Master", "music": "Music", "sfx": "SFX"}

var volumes := {"master": 0.8, "music": 0.8, "sfx": 0.8}
var _gen := {}           # name -> AudioStream
var _files := {}         # name -> AudioStream or null (cached lookup)
var _pool2d: Array[AudioStreamPlayer] = []
var _pool3d: Array[AudioStreamPlayer3D] = []
var _silent := false


func _ready() -> void:
	_silent = DisplayServer.get_name() == "headless"
	var cf := ConfigFile.new()
	if cf.load(CONFIG_PATH) == OK:
		for k in volumes:
			volumes[k] = clampf(float(cf.get_value("client", "vol_" + k, volumes[k])), 0.0, 1.0)
	for k in volumes:
		_apply(k)
	register_generated("level_up", _make_level_up())


func register_generated(sfx_name: String, stream: AudioStream) -> void:
	_gen[sfx_name] = stream


func has(sfx_name: String) -> bool:
	return _stream(sfx_name) != null


func _stream(sfx_name: String) -> AudioStream:
	if _gen.has(sfx_name):
		return _gen[sfx_name]
	if not _files.has(sfx_name):
		var s: AudioStream = null
		for ext in ["ogg", "wav"]:
			var p := "res://assets/sfx/%s.%s" % [sfx_name, ext]
			if ResourceLoader.exists(p):
				s = load(p)
				break
		_files[sfx_name] = s
	return _files[sfx_name]


## at: null = UI/non-positional; Vector3 or Node3D = positional.
func play(sfx_name: String, at = null) -> void:
	if _silent:
		return
	var s := _stream(sfx_name)
	if s == null:
		return
	if at == null:
		var p := _free2d()
		if p != null:
			p.stream = s
			p.bus = &"UI"
			p.play()
		return
	var pos: Vector3
	if at is Node3D:
		if not is_instance_valid(at) or not (at as Node3D).is_inside_tree():
			return
		pos = (at as Node3D).global_position
	elif at is Vector3:
		pos = at
	else:
		return
	var q := _free3d()
	if q != null:
		q.stream = s
		q.bus = &"SFX"
		q.global_position = pos
		q.play()


func _free2d() -> AudioStreamPlayer:
	for p in _pool2d:
		if not p.playing:
			return p
	if _pool2d.size() >= POOL:
		return null
	var p := AudioStreamPlayer.new()
	add_child(p)
	_pool2d.append(p)
	return p


func _free3d() -> AudioStreamPlayer3D:
	for p in _pool3d:
		if not p.playing:
			return p
	if _pool3d.size() >= POOL:
		return null
	var p := AudioStreamPlayer3D.new()
	add_child(p)
	_pool3d.append(p)
	return p


## kind: "master" | "music" | "sfx"; v 0..1. Applies to the bus now; save=true also writes client.cfg.
func set_volume(kind: String, v: float, save := false) -> void:
	volumes[kind] = clampf(v, 0.0, 1.0)
	_apply(kind)
	if save:
		var key := "vol_" + kind
		if Net.main != null and Net.main.get("menu") != null:
			Net.main.menu.remember(key, volumes[kind])  # keep menu_ui's in-memory cfg in sync
		else:
			var cf := ConfigFile.new()
			cf.load(CONFIG_PATH)
			cf.set_value("client", key, volumes[kind])
			cf.save(CONFIG_PATH)


func _apply(kind: String) -> void:
	var i := AudioServer.get_bus_index(BUS_FOR[kind])
	if i < 0:
		return
	var v: float = volumes[kind]
	AudioServer.set_bus_volume_db(i, linear_to_db(v))
	AudioServer.set_bus_mute(i, v <= 0.001)


## One short rising chime (C5 E5 G5 C6, sine, generated in memory).
func _make_level_up() -> AudioStreamWAV:
	var rate := 22050
	var notes := [523.25, 659.25, 783.99, 1046.5]
	var step := 0.09
	var total := int(rate * (step * notes.size() + 0.35))
	var data := PackedByteArray()
	data.resize(total * 2)
	for i in total:
		var t := float(i) / rate
		var k := mini(int(t / step), notes.size() - 1)
		var lt := t - k * step
		var env := minf(1.0, lt * 200.0) * exp(-lt * 9.0)
		var s := sin(TAU * notes[k] * t) * env * 0.35
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav
