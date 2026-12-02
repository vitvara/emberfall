class_name PlayerController
extends Node3D
## Keyboard + mouse control of the player's Unit, plus the orbit camera.

signal error_message(text: String)
signal toggle_character_sheet
signal ground_mode(text: String)

var world  # RaidWorld
var unit: Unit
var autoplay := false
var camera: Camera3D
var ring: MeshInstance3D

var yaw := 0.0
var pitch := 0.6
var dist := 14.0
var top_down := false
var _rmb := false
var _rmb_at := Vector2.ZERO   # where the cursor was when the right button went down (put back on release)
## Camera pitch range (radians): below 0 the camera is under the hero's eye line, slides along the ground
## and the view tilts up toward the sky; near PITCH_MAX it looks almost straight down.
const PITCH_MIN := -0.9
const PITCH_MAX := 1.48
var _trauma := 0.0
var ground_aid := ""
var blocked := false  # the Esc menu is open
var local_only := false  # the Outpost: skills and targets stay in this game, nothing goes to the realm
var reticle: MeshInstance3D
var reticle_mat: StandardMaterial3D
var _cine := 0.0  # 0..1: how much the camera looks toward the dragon while it flies in


func setup(w, u: Unit, auto: bool) -> void:
	world = w
	unit = u
	autoplay = auto
	if not autoplay:
		unit.brain = self
	camera = Camera3D.new()
	camera.fov = 70.0
	camera.far = 400.0
	add_child(camera)
	camera.make_current()
	world.shake.connect(func(v: float): _trauma = minf(1.0, _trauma + v))
	ring = Models.make_target_ring()
	ring.visible = false
	add_child(ring)
	reticle = Vfx.rune_decal(Color(0.45, 1.0, 0.55), 1.0, 0.95)
	reticle_mat = reticle.material_override as StandardMaterial3D
	reticle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	reticle.visible = false
	add_child(reticle)
	_update_camera()


## Called by RaidWorld every tick (as the player's brain).
func tick(delta: float) -> void:
	if autoplay or blocked or not unit.alive or unit.is_dashing():
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return  # typing in chat
	if unit.flying:
		_tick_orb(delta)
		return
	var input := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		input.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S):
		input.y += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		input.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		input.x += 1.0
	if input != Vector2.ZERO:
		var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
		var rgt := Vector3(cos(yaw), 0, -sin(yaw))
		var dir := (fwd * -input.y + rgt * input.x).normalized()
		unit.move_toward_point(unit.flat_pos() + dir * 5.0, delta, GameData.MOVE_SPEED * speed_boost)
	elif unit.target != null and unit.target != unit:
		unit.face_toward(unit.target)


# ------------------------------------------------------------------ dev: the debug orb (debug builds only)

const ORB_SPEED := 16.0
var speed_boost := 1.0              # Speed ×3 toggles this between 1 and 3
var _orb: Node3D


## Turn the hero into a glowing orb that flies where the camera looks (W/A/S/D, Space up, Shift down),
## through anything and anywhere; off again drops them back onto walkable ground.
func set_orb(on: bool) -> void:
	if unit == null or on == unit.flying:
		return
	unit.flying = on
	if unit.model != null:
		unit.model.visible = not on
	if on:
		_orb = _make_orb()
		unit.add_child(_orb)
		unit.position.y += 1.2
	else:
		if _orb != null:
			_orb.queue_free()
			_orb = null
		unit.position = world.clamp_to_arena(unit.position)
		unit.grounded = false   # (falls back to the ground)
		unit.vy = 0.0


func set_speed_boost(on: bool) -> void:
	speed_boost = 3.0 if on else 1.0


func _tick_orb(delta: float) -> void:
	var fwd := -Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))   # (where the camera looks)
	var rgt := Vector3(cos(yaw), 0, -sin(yaw))
	var v := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		v += fwd
	if Input.is_physical_key_pressed(KEY_S):
		v -= fwd
	if Input.is_physical_key_pressed(KEY_A):
		v -= rgt
	if Input.is_physical_key_pressed(KEY_D):
		v += rgt
	if Input.is_physical_key_pressed(KEY_SPACE):
		v += Vector3.UP
	if Input.is_physical_key_pressed(KEY_SHIFT):
		v -= Vector3.UP
	if v != Vector3.ZERO:
		unit.position += v.normalized() * ORB_SPEED * speed_boost * delta
		unit.moved_this_tick = true
	if _orb != null:
		_orb.rotation.y += delta * 1.5
		_orb.position.y = 0.9 + sin(Time.get_ticks_msec() * 0.003) * 0.12


static func _make_orb() -> Node3D:
	var root := Node3D.new()
	root.name = "DebugOrb"
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.35
	sm.height = 0.7
	core.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.75, 0.95, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.45, 0.85, 1.0)
	m.emission_energy_multiplier = 3.0
	core.material_override = m
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(core)
	var halo := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.6
	hm.height = 1.2
	halo.mesh = hm
	var hmat := StandardMaterial3D.new()
	hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hmat.albedo_color = Color(0.5, 0.9, 1.0, 0.18)
	hmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo.material_override = hmat
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(halo)
	var l := OmniLight3D.new()
	l.light_color = Color(0.55, 0.9, 1.0)
	l.light_energy = 1.5
	l.omni_range = 6.0
	root.add_child(l)
	root.position.y = 0.9
	return root


func _process(delta: float) -> void:
	if unit == null:
		return
	if selected != null and (not is_instance_valid(selected) or (not selected.alive and selected.team == "enemy")):
		_set_selected(null)
	if _dev_select != "" and selected == null:   # dev: --select=<name part> picks that unit (screenshots)
		for n in get_tree().get_nodes_in_group("units"):
			if n is Unit and n != unit and n.is_visible_in_tree() and n.unit_name.containsn(_dev_select):
				_set_selected(n)
				break
	var tg := unit.target
	if tg != null and ((not tg.alive and tg.team != unit.team) or tg.untargetable):
		unit.target = null
	if ground_aid != "":
		if not unit.alive:
			_cancel_ground()
		else:
			var p := _mouse_ground()
			var ab: Dictionary = GameData.ABILITIES[ground_aid]
			var r: float = ab.get("radius", 6.0)
			reticle.visible = true
			reticle.rotation.y += delta * 1.2
			reticle.position = Vector3(p.x, 0, p.z)
			reticle.scale = Vector3(r, 1, r)
			_drape_disc(reticle, p, r)
	_trauma = maxf(0.0, _trauma - _delta_guard(delta) * 1.6)
	var arriving: bool = world is RaidWorld and world.boss != null and world.boss_phase() == 0
	_cine = move_toward(_cine, 1.0 if arriving else 0.0, _delta_guard(delta) * 0.8)
	_update_camera()
	_update_ring()
	_update_cursor()


## The sword over an enemy, the rune ring while placing a ground skill, the arrow otherwise (and over the UI).
func _update_cursor() -> void:
	var kind := "point"
	if not blocked and not _rmb and get_viewport().gui_get_hovered_control() == null:
		if ground_aid != "":
			kind = "aim"
		else:
			var u := _unit_at(get_viewport().get_mouse_position())
			if u != null and u.team != unit.team:
				kind = "attack"
			elif u == null and _well_under(get_viewport().get_mouse_position()) >= 0:
				kind = "hand"
	Cursors.use(kind)
	_well_tip(kind == "hand")


func _exit_tree() -> void:
	Cursors.use("point")


func _delta_guard(d: float) -> float:
	return clampf(d, 0.0, 0.1)


var _clip_d := 1e9   # (camera distance after occlusion, smoothed)


func _update_camera() -> void:
	var focus := unit.position + Vector3(0, 1.6, 0)
	var off := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	if world.has_method("camera_clip"):
		# Buildings, props and hillsides block the view: come in in front of them at once, ease back out
		# after. A low camera is tested along the ground it will slide on (not through it), so looking up
		# from below the eye line doesn't pull the camera onto the hero.
		var end := focus + off * (1.0 + 0.6 / dist)
		if world.terrain_ground:
			end.y = maxf(end.y, world.ground_y(end.x, end.z) + 0.7)
		else:
			end.y = maxf(end.y, unit.position.y + 0.5)
		var f: float = world.camera_clip(focus, end)
		var want := maxf(dist * f - 0.6, minf(1.2, dist))
		_clip_d = want if want < _clip_d else lerpf(_clip_d, want, 1.0 - exp(-3.0 * get_process_delta_time()))
		off *= _clip_d / dist
	camera.position = focus + off
	if world.terrain_ground:   # (on the hills: never down inside the slope behind the hero)
		var g: float = world.ground_y(camera.position.x, camera.position.z) + 0.7
		if camera.position.y < g:
			camera.position.y = g
	elif camera.position.y < unit.position.y + 0.5:   # (flat worlds: stay above the floor)
		camera.position.y = unit.position.y + 0.5
	var look := global_transform * focus  # focus is local (the Outpost sits off-origin)
	if pitch < 0.0:   # (under the eye line: the view tilts up past the hero toward the sky)
		look += Vector3(0, -pitch * 0.55 * minf(_clip_d, dist), 0)
	if _cine > 0.0:
		# Vyrathax flying in: lean the view up toward him (eased), then hand it back for the fight
		var e := _cine * _cine * (3.0 - 2.0 * _cine)
		look = look.lerp(world.boss.global_position + Vector3(0, 3.0, 0), e * 0.6)
	camera.look_at(look, Vector3.UP)
	if _trauma > 0.0:
		var s := _trauma * _trauma
		camera.position += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.35 * s
		camera.rotation.z += randf_range(-1, 1) * 0.03 * s


func _gy(x: float, z: float) -> float:
	return world.ground_y(x, z) if world.terrain_ground else 0.0


## Rebuilds a disc mesh (unit radius, UV 0..1) whose vertices follow the hills, so the placement circle bends with the ground.
func _drape_disc(mi: MeshInstance3D, c: Vector3, r: float) -> void:
	const N := 28
	var rot := mi.rotation.y
	var cs := cos(rot)
	var sn := sin(rot)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in N + 1:
		for i in N + 1:
			var x := (float(i) / N) * 2.0 - 1.0
			var z := (float(j) / N) * 2.0 - 1.0
			var wx := c.x + (x * cs + z * sn) * r
			var wz := c.z + (-x * sn + z * cs) * r
			verts.append(Vector3(x, _gy(wx, wz) + 0.1, z))   # (node sits at c.x, 0, c.z with scale r: y unscaled)
			uvs.append(Vector2(float(i) / N, float(j) / N))
	for j in N:
		for i in N:
			var a := j * (N + 1) + i
			idx.append_array([a, a + 1, a + N + 1, a + 1, a + N + 2, a + N + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.mesh = am
	(mi.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED


## Same for the target ring: a thin strip round the unit that hugs the slope.
func _drape_ring(mi: MeshInstance3D, c: Vector3, r: float) -> void:
	const SEG := 48
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for k in SEG:
		var a := TAU * k / SEG
		for rr in [r * 0.92, r]:
			var x: float = c.x + cos(a) * rr
			var z: float = c.z + sin(a) * rr
			verts.append(Vector3(x - c.x, _gy(x, z) + 0.12, z - c.z))
	for k in SEG:
		var n := (k + 1) % SEG
		var i0 := k * 2
		var i1 := n * 2
		idx.append_array([i0, i0 + 1, i1, i0 + 1, i1 + 1, i1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.mesh = am
	(mi.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED


func _update_ring() -> void:
	var t := unit.target
	if t == null:
		ring.visible = false
		return
	ring.visible = true
	var r := t.radius + 0.4
	ring.scale = Vector3.ONE
	ring.position = Vector3(t.position.x, 0, t.position.z)
	_drape_ring(ring, t.position, r)
	var m := ring.material_override as StandardMaterial3D
	m.albedo_color = Color(1, 0.3, 0.25) if t.team == "enemy" else Color(0.3, 1, 0.4)


func _unhandled_input(event: InputEvent) -> void:
	if blocked:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if ground_aid != "" and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_cast_ground(_mouse_ground())
			return
		if ground_aid != "" and mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_cancel_ground()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed and not _rmb:
				_rmb_at = mb.position
			_rmb = mb.pressed
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _rmb else Input.MOUSE_MODE_VISIBLE
			if not _rmb:   # (leaving captured mode centres the cursor: put it back where the drag began)
				get_viewport().warp_mouse(_rmb_at)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			dist = maxf(5.0, dist - 1.5)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			dist = minf(40.0, dist + 1.5)
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_pick(mb.position)
	elif event is InputEventMouseMotion and _rmb:
		var mm := event as InputEventMouseMotion
		yaw -= mm.relative.x * 0.006
		pitch = clampf(pitch + mm.relative.y * 0.005, PITCH_MIN, PITCH_MAX)
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k >= KEY_1 and k <= KEY_7:
			use_slot(k - KEY_1)
		elif k == KEY_TAB:
			_cycle_enemy()
		elif k == KEY_SPACE:
			if not autoplay:
				unit.jump()
		elif k >= KEY_F1 and k <= KEY_F5:
			var party: Array = world.party_all()
			var idx := k - KEY_F1
			if idx < party.size():
				set_target(party[idx])
		elif k == KEY_ESCAPE:
			if ground_aid != "":
				_cancel_ground()
			else:
				set_target(null)
		elif k == KEY_C:
			toggle_character_sheet.emit()
		elif k == KEY_V:
			# Toggle top-down (overhead) and close behind-the-back camera
			top_down = not top_down
			pitch = 1.05 if top_down else 0.4
			dist = 24.0 if top_down else 12.0


func use_slot(i: int) -> void:
	if autoplay or not unit.alive or i >= unit.ability_ids.size():
		return
	var aid: String = unit.ability_ids[i]
	var ab: Dictionary = GameData.ABILITIES[aid]
	if ab["target"] == "ground":
		if ground_aid == aid:
			_cast_ground(_mouse_ground())  # press the key again to cast at the cursor
			return
		var check := unit.can_use(aid, null, unit.flat_pos())
		if check != "" and check != "GCD":
			error_message.emit(check)
			return
		ground_aid = aid
		ground_mode.emit("Click the ground to place %s  ·  right-click / Esc to cancel" % ab["name"])
		return
	_cancel_ground()
	var tgt := unit.target
	if ab["target"] == "enemy" and (tgt == null or tgt.team == unit.team):
		tgt = _nearest_enemy()
		set_target(tgt)
	var err := _use(aid, tgt, null)
	if err != "" and err != "GCD":
		error_message.emit(err)


var _dev_select := _cmd_select()
var selected: Unit = null   # the clicked monster / NPC (the HUD target frame, the highlighted plate)


static func _cmd_select() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--select="):
			return a.substr(9)
	return ""


func _set_selected(u: Unit) -> void:
	if selected != null and is_instance_valid(selected) and selected != u:
		selected.set_selected(false)
	selected = u
	if u != null:
		u.set_selected(true)


## Changes our target and tells the server when we are a network client.
func set_target(u: Unit) -> void:
	unit.target = u
	_set_selected(u)
	if Net.is_client() and not local_only:
		Net.send_target(u)


## Uses an ability: locally (solo / host) or by asking the server (client).
func _use(aid: String, tgt: Unit, point) -> String:
	if not Net.is_client() or local_only:
		return unit.use_ability(aid, tgt, point)
	var err := unit.can_use(aid, tgt, point)
	if err == "":
		Net.send_ability(aid, tgt if tgt != null else unit.target, point)
		var ab: Dictionary = GameData.ABILITIES[aid]
		if ab["gcd"]:
			unit.gcd_remaining = unit.gcd_total
	return err


func select(u: Unit) -> void:
	if u != null and (u.alive or u.team == unit.team):
		set_target(u)


## Mouse ray onto the ground, clamped to the pending skill's range.
func _mouse_ground(screen_pos = null) -> Vector3:
	var mp: Vector2 = screen_pos if screen_pos is Vector2 else get_viewport().get_mouse_position()
	var from := camera.project_ray_origin(mp)
	var dir := camera.project_ray_normal(mp)
	var p := unit.flat_pos()
	if world.terrain_ground:
		# March the ray down onto the hills (map space), then refine between the last two steps
		var a := (world as Node3D).to_local(from)
		var dl := (world as Node3D).global_basis.inverse() * dir
		var t := 0.0
		var prev := 0.0
		while t < 260.0:
			var q := a + dl * t
			if q.y <= world.ground_y(q.x, q.z):
				for i in 6:
					var mid := (prev + t) * 0.5
					var qm := a + dl * mid
					if qm.y <= world.ground_y(qm.x, qm.z):
						t = mid
					else:
						prev = mid
				p = a + dl * t
				break
			prev = t
			t += 1.5
	elif dir.y < -0.001:
		# The ray is in world space; skills work in the map's own space (the Outpost sits off-origin)
		p = (world as Node3D).to_local(from + dir * (-from.y / dir.y))
	p.y = 0.0
	var ab: Dictionary = GameData.ABILITIES.get(ground_aid, {})
	var rng: float = ab.get("range", 30.0)
	var off := p - unit.flat_pos()
	if off.length() > rng:
		p = unit.flat_pos() + off.normalized() * rng
	return world.clamp_to_arena(p)


func _cast_ground(p: Vector3) -> void:
	if ground_aid == "":
		return
	var err := _use(ground_aid, null, p)
	if err == "GCD":
		return  # keep aiming, try again
	if err != "":
		error_message.emit(err)
	_cancel_ground()


func _cancel_ground() -> void:
	if ground_aid == "":
		return
	ground_aid = ""
	reticle.visible = false
	ground_mode.emit("")


func _nearest_enemy() -> Unit:
	var best: Unit = null
	for e in world.enemies_alive():
		if best == null or unit.distance_to_unit(e) < unit.distance_to_unit(best):
			best = e
	return best


func _cycle_enemy() -> void:
	var foes: Array = world.enemies_alive()
	if foes.is_empty():
		return
	foes.sort_custom(func(a, b): return unit.distance_to_unit(a) < unit.distance_to_unit(b))
	var idx := foes.find(unit.target)
	set_target(foes[(idx + 1) % foes.size()])


func _pick(screen_pos: Vector2) -> void:
	var best := _unit_at(screen_pos)
	if best != null:
		if best.untargetable:   # (a person to talk to: selected, not a target for skills)
			_set_selected(best)
		else:
			set_target(best)
		return
	var k := _well_under(screen_pos)   # (a village well: bind it as the respawn point)
	if k >= 0:
		world.prologue.bind_well(k)
	else:
		set_target(null)   # empty ground: deselect


## The prologue village whose well is under the screen point (index), -1 if none.
func _well_under(screen_pos: Vector2) -> int:
	var pw = world.get("prologue")
	return -1 if pw == null else int(pw.well_pick(camera, screen_pos))


var _tip: Label

## "Bind here" beside the cursor while it is over a well.
func _well_tip(show: bool) -> void:
	if _tip == null:
		if not show:
			return
		var layer := CanvasLayer.new()
		layer.layer = 50
		add_child(layer)
		_tip = Label.new()
		_tip.text = "Bind here"
		_tip.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
		_tip.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		_tip.add_theme_constant_override("outline_size", 6)
		_tip.add_theme_font_size_override("font_size", 18)
		_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(_tip)
	_tip.visible = show
	if show:
		_tip.position = get_viewport().get_mouse_position() + Vector2(18, 20)


## The unit drawn under a screen point (nearest to it within a click's reach), or null.
func _unit_at(screen_pos: Vector2) -> Unit:
	var best: Unit = null
	var best_d := INF
	var cands: Array = world.units.duplicate()
	for n in get_tree().get_nodes_in_group("units"):   # (plus the people, who are not in world.units)
		if n is Unit and n.team == "npc" and n.is_visible_in_tree():
			cands.append(n)
	for u in cands:
		if not u.alive or (u.untargetable and u.team != "npc"):
			continue
		var creature: bool = u.model is CreatureRig
		var p: Vector3 = u.global_position + Vector3(0, u.chest_height if creature else (3.0 if u.is_boss else 1.0), 0)  # world space for the camera
		if camera.is_position_behind(p):
			continue
		var sp := camera.unproject_position(p)
		var d := sp.distance_to(screen_pos)
		var thresh := 160.0 if u.is_boss else 45.0
		if creature:   # (H10: a creature's reach on screen is its body: radius at that depth, plus a little slack)
			var edge := camera.unproject_position(p + camera.global_basis.x * (u.radius + 0.15))
			thresh = clampf(sp.distance_to(edge) * 1.25, 22.0, 160.0)
		if d < thresh and d < best_d:
			best = u
			best_d = d
	return best
