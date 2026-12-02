class_name MobBrain
extends RefCounted
## An ordinary monster out in the world: stands at its post until a hero comes close (or hits it),
## pulls its whole group, chases and strikes, and walks home to reset if dragged too far or if its
## target dies. Optional special: a fire nova (a ground hazard the hero can step out of).

var unit: Unit
var world   # the HubWorld (any RaidWorld with a player)
var region   # the WorldRegion that owns this monster (its group pulls and novas), or null
var home := Vector3.ZERO
var home_yaw := 0.0
var group := 0
var aggro_radius := 10.0
var leash := 30.0
var damage := 100.0
var interval := 2.0
var speed := 5.2
var reach := GameData.MELEE_RANGE
var label := "Strike"
var nova_every := 0.0           # > 0: cast a fire nova around itself this often
var nova_damage := 0.0
var swarm_every := 0.0          # > 0: Rat King "Rise, my children!": a rat swarm out of the walls this often
var plague_every := 0.0         # > 0: Rat King plague pools under heroes, once he is below half HP
var _swarm := 20.0
var _plague := 6.0
var tail_swap_every := 0.0      # > 0: Rat King tail swap: a low sweep across the arena, everyone must jump
var tail_swap_dmg := 0.5        # (fraction of max HP taken by anyone still on the ground)
var _tail := 12.0
var _tail_wind := 0.0
const TAIL_WIND := 1.6
var _swing := 0.8
var _nova := 6.0
var _returning := false
var _stuck_t := 0.0
var _detour_t := 0.0
var _detour_side := 1.0


## Birds (MB7): idle, they circle their home on a loop of this radius (the rig carries them up in the air).
const CIRCLE_R := 7.0
var flier := false
var _orbit := randf() * TAU


func _init(u: Unit, w) -> void:
	unit = u
	world = w
	home = u.position
	home_yaw = u.rotation.y
	flier = u.model is CreatureRig and (u.model as CreatureRig).is_bird()


func tick(delta: float) -> void:
	if not unit.alive:
		return
	if _returning:
		unit.target = null
		if _steer(home, delta, 1.3):
			_returning = false
			unit.rotation.y = home_yaw
			unit.hp = unit.max_hp
			unit.in_combat = false
		return
	var tgt := unit.get_threat_target()
	if tgt == null or not tgt.alive:
		var p: Unit = world.player
		if p != null and p.alive and unit.flat_pos().distance_to(p.flat_pos()) < aggro_radius:
			(region if region != null else world).pull_group(group, p)
			tgt = p
		elif unit.in_combat:
			_go_home()
			return
		else:
			if flier:
				_circle(delta)
			return
	if unit.flat_pos().distance_to(home) > leash:
		_go_home()
		return
	unit.target = tgt
	unit.in_combat = true
	if not unit.in_range(tgt, reach - 1.6):
		_steer(tgt.flat_pos(), delta)
	else:
		unit.turn_toward(tgt, delta, 14.0)
	if unit.in_range(tgt, reach):
		unit.turn_toward(tgt, delta, 14.0)
	_swing -= delta
	if _swing <= 0.0 and unit.in_range(tgt, reach):
		_swing = hit_interval()
		unit.face_toward(tgt)
		world.on_auto_attack(unit, tgt)
		tgt.take_damage(hit_damage() * unit.get_mod("damage_done"), "physical", unit, label, false, 1.0, true)
	if tail_swap_every > 0.0:
		_tick_tail_swap(delta)
	if swarm_every > 0.0:
		_swarm -= delta
		if _swarm <= 0.0:
			_swarm = swarm_every
			world.spawn_swarm(unit, 4)
	if plague_every > 0.0 and unit.hp < unit.max_hp * 0.5:
		_plague -= delta
		if _plague <= 0.0:
			_plague = plague_every
			_plague_pools()
	if nova_every > 0.0:
		_nova -= delta
		if _nova <= 0.0:
			_nova = nova_every
			(region if region != null else world).mob_nova(unit, nova_hit())


## Tail swap: a 1.6 s wind-up (red disc pulses on the floor, the King rears), then a huge glowing tail arm sweeps a full
## circle round him in 1.2 s at floor height. Anyone on the ground when the arm passes loses half their HP; jump over it.
const TAIL_SWEEP := 1.2
const TAIL_LEN := 15.0
var _arm: Node3D
var _arm_t := 0.0
var _arm_hit: Array = []


func _tick_tail_swap(delta: float) -> void:
	if _arm != null:
		_arm_t += delta
		var th := _arm_t / TAIL_SWEEP * TAU
		_arm.rotation.y = th
		world.sweep_arm = {"pos": unit.position, "yaw": th}
		for p in world.party_alive():
			if _arm_hit.has(p) or p.air_height() > 0.4:
				continue
			var d: Vector3 = p.position - unit.position
			if Vector2(d.x, d.z).length() > TAIL_LEN:
				continue
			if absf(angle_difference(th, atan2(-d.z, d.x))) < 0.4:
				_arm_hit.append(p)
				p.take_damage(p.max_hp * tail_swap_dmg, "physical", unit, "Tail Swap", false, 0.0, false)
				world.shake.emit(1.0)
		if _arm_t >= TAIL_SWEEP:
			_arm.queue_free()
			_arm = null
			world.sweep_arm = {}
		return
	if _tail_wind > 0.0:
		_tail_wind -= delta
		if _tail_wind <= 0.0:
			_start_sweep()
		return
	_tail -= delta
	if _tail <= 0.0:
		_tail = tail_swap_every
		_tail_wind = TAIL_WIND
		if unit.model != null and unit.model.has_method("play"):
			unit.model.play("lash")
		var h := Hazard.circle(unit.position, TAIL_LEN, TAIL_WIND, 0.0, "Tail Swap", unit)
		h.color = Color(0.85, 0.15, 0.35)
		world.add_hazard(h)
		world._say("The Rat King rears his tail — JUMP over it!", Color(1, 0.35, 0.25))
		print("[king] tail swap wind-up (t=%.0fs)" % world.fight_time)


## Plague pools (below 50% HP): a green puddle of rot under each of up to 3 heroes; it warns 1.5 s, then eats 10 s of HP.
func _plague_pools() -> void:
	var heroes: Array = world.party_alive()
	heroes.shuffle()
	var n := mini(3, heroes.size())
	for i in n:
		var h := Hazard.circle((heroes[i] as Unit).position, 3.0, 1.5, unit.mob_hit * 0.25, "Plague Pool", unit)
		h.duration = 10.0
		h.school = "nature"
		h.color = Color(0.45, 0.8, 0.15)
		world.add_hazard(h)
	world._say("Rot seeps up through the floor — MOVE!", Color(0.6, 1.0, 0.3))
	print("[king] plague pools under %d heroes (t=%.0fs, King %d%%)" % [n, world.fight_time, int(100.0 * unit.hp / unit.max_hp)])


func _start_sweep() -> void:
	_arm_t = 0.0
	_arm_hit.clear()
	_arm = Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(TAIL_LEN, 0.7, 1.6)
	mi.mesh = bm
	mi.position = Vector3(TAIL_LEN * 0.5, 0.35, 0)
	mi.material_override = Vfx.glow_mat(Color(1, 0.3, 0.12), 0.85)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arm.add_child(mi)
	var core := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(TAIL_LEN, 0.3, 0.5)
	core.mesh = cm
	core.position = Vector3(TAIL_LEN * 0.5, 0.45, 0)
	core.material_override = Vfx.glow_mat(Color(1, 0.9, 0.6), 1.0)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arm.add_child(core)
	world.add_child(_arm)
	_arm.position = Vector3(unit.position.x, world.ground_y(unit.position.x, unit.position.z), unit.position.z)
	world.shake.emit(0.6)
	if unit.model != null and unit.model.has_method("play"):
		unit.model.play("heavy")


## Leveled mobs (unit.mob_hit > 0) hit for Progression.mob numbers; the dicts' damage/interval are legacy only.
func hit_damage() -> float:
	return unit.mob_hit if unit.mob_hit > 0.0 else damage


func hit_interval() -> float:
	return unit.mob_swing if unit.mob_hit > 0.0 else interval


## The nova keeps its legacy ratio to the auto attack (nova_damage / damage) times the mob's hit.
func nova_hit() -> float:
	if unit.mob_hit > 0.0 and damage > 0.0:
		return nova_damage / damage * unit.mob_hit
	return nova_damage


## Walk toward a point; if a building or cart blocks the way (barely moving), sidestep around it for a moment.
func _steer(goal: Vector3, delta: float, k := 1.0) -> bool:
	var before := unit.flat_pos()
	var aim := goal
	if _detour_t > 0.0:
		_detour_t -= delta
		var to := goal - before
		to.y = 0.0
		aim = before + to.normalized().rotated(Vector3.UP, 1.2 * _detour_side) * 4.0
	var arrived := unit.move_toward_point(aim, delta, speed * k)
	var moved := unit.flat_pos().distance_to(before)
	if moved < speed * k * delta * 0.3 and not arrived:
		_stuck_t += delta
		if _stuck_t > 0.25:
			_stuck_t = 0.0
			_detour_t = 0.8
			_detour_side = -_detour_side if randf() < 0.3 else _detour_side
	else:
		_stuck_t = 0.0
	return arrived and _detour_t <= 0.0


## An idle bird: loops round its home at cruising speed, facing the way it flies.
func _circle(delta: float) -> void:
	_orbit += delta * speed * 0.45 / CIRCLE_R
	var goal := home + Vector3(cos(_orbit), 0, sin(_orbit)) * CIRCLE_R
	_steer(goal, delta, 0.45)


func _go_home() -> void:
	_returning = true
	unit.threat.clear()
	unit.damage_by.clear()
	unit.target = null
