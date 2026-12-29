class_name FpvStrike
extends Node3D

## Kamikaze mode: destroy every unmanned target with a limited number of one-way
## drones. Places targets on free ground of any map and scores hits. The vehicles stay
## parked but defend themselves; vehicles.gd holds their looks and weapons.

signal mission_over(won: bool)
signal drone_hit(damage: float)

const TARGETS := 8
const DRONES := 8
const BLAST := 3.2  # metres from the hull that still count as a hit
const FUEL_BLAST := 11.0  # burning fuel takes neighbours with it
const HIT_SPEED := 2.2  # the wires in front set it off at a touch
const BLIND := 0.55  # seconds without a picture before the blast is shown
const DRONE_BONUS := 50
const EXPOSURE := 0.045  # seconds of flight that a bullet smears over

const GUN_RANGE := 75.0
const MISSILE_RANGE := 140.0
const MISSILE_SPEED := 25.0
const MISSILE_TURN := 1.25  # radians per second; a hard turn or cover shakes it off
const MISSILE_LIFE := 7.0
const CALM_START := 2.5  # seconds before anyone shoots at a new drone
const MAX_SHOOTERS := 3  # only the closest few fire at once
const RIFLE_SPEED := 95.0
const RIFLE_DAMAGE := 8.0
const RIFLE_DAMAGE_CALM := 4.5  # outside of missions
const PATCH_UP := 7.0  # hull points per second that come back outside of missions

var drone: FpvDrone
var world: FpvWorld
var active: bool = false
var targets: Array[Dictionary] = []
var destroyed: int = 0
var drones_left: int = DRONES
var score: int = 0
var last_hits: int = 0
var hull: float = 100.0
var missiles: Array[Dictionary] = []

var _rng := RandomNumberGenerator.new()
var _stage: Node3D  # everything belonging to the current mission
var _run: int = 0
var _shots: Array[Dictionary] = []
var _tracers: MultiMesh
var _air_time: float = 0.0
var _round: int = 0
var _nobody: Array[RID] = []
var _rifles: Array[AudioStreamPlayer3D] = []
var _since_hit: float = 0.0
var _hit_sound: AudioStreamPlayer
var _lock_sound: AudioStreamPlayer
var _burnt: ShaderMaterial
var _boom: AudioStreamPlayer
var _flash: OmniLight3D
var _shake: float = 0.0
var _view: Transform3D
var _watching: bool = false
var _pending: Array[Callable] = []  # effects held back until the picture returns
var _pending_in: float = 0.0


func _ready() -> void:
	_rng.randomize()
	_burnt = FpvVehicles.paint("concrete", Color(0.07, 0.065, 0.06))
	_burnt.set_shader_parameter("heat", 1.0)
	_build_tracers()
	for i in 5:
		var rifle := AudioStreamPlayer3D.new()
		rifle.stream = load("res://assets/gun.wav")
		rifle.unit_size = 11.0
		rifle.max_distance = 220.0
		add_child(rifle)
		_rifles.append(rifle)
	_hit_sound = _player("hit")
	_lock_sound = _player("lock")
	_boom = _player("explosion")
	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.62, 0.3)
	_flash.omni_range = 45.0
	_flash.light_energy = 0.0
	add_child(_flash)


func _player(sound: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = load("res://assets/%s.wav" % sound)
	player.max_polyphony = 4
	add_child(player)
	return player


func _build_tracers() -> void:
	# Two crossed uses of one mesh: a ribbon turned to the camera by the shader, and a glow.
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(1, 1, 0), Vector3(-1, 1, 0)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.RIGHT, Vector2.RIGHT, Vector2.RIGHT, Vector2.RIGHT])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
	var streak := ArrayMesh.new()
	streak.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var glow := ShaderMaterial.new()
	glow.shader = load("res://shaders/tracer.gdshader")
	streak.surface_set_material(0, glow)
	_tracers = MultiMesh.new()
	_tracers.transform_format = MultiMesh.TRANSFORM_3D
	_tracers.use_colors = true
	_tracers.mesh = streak
	_tracers.instance_count = 128
	_tracers.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = _tracers
	node.custom_aabb = AABB(Vector3.ONE * -2000.0, Vector3.ONE * 4000.0)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


## Starts a fresh mission on the current map.
func begin(p_world: FpvWorld) -> void:
	stop()
	world = p_world
	active = true
	_stage = Node3D.new()
	add_child(_stage)
	var run := _run
	# A new map's colliders only answer queries after a physics step.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if run == _run:
		_place_targets()


func stop() -> void:
	_run += 1
	_pending.clear()
	active = false
	_watching = false
	targets.clear()
	_clear_shots()
	hull = 100.0
	_air_time = 0.0
	destroyed = 0
	drones_left = DRONES
	score = 0
	_flash.light_energy = 0.0
	if _stage != null:
		_stage.queue_free()
		_stage = null


# --- Placing ------------------------------------------------------------------

func _place_targets() -> void:
	var order := ["TANK", "CAR", "FUEL", "SAM", "TRUCK", "FUEL", "TANK", "CAR"]
	var home := Vector2(world.spawn_position.x, world.spawn_position.z)
	var reach := minf(world.flight_radius * 0.45, 190.0)
	for i in TARGETS:
		var kind: String = order[i]
		for attempt in 400:
			var p := world.center.lerp(home, 0.35) + Vector2.from_angle(_rng.randf() * TAU) * reach * sqrt(_rng.randf())
			# Whatever follows a fuel depot is parked beside it, for chain reactions.
			var beside: bool = i > 0 and order[i - 1] == "FUEL" and not targets.is_empty() and attempt < 200
			if beside:
				p = targets[-1]["at"] + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(9.0, 11.0)
			if p.distance_to(home) < 22.0 or _near_target(p, 8.9 if beside else 14.0):
				continue
			var yaw := _rng.randf() * TAU
			if not _is_clear(p, yaw):
				continue
			_add_target(kind, p, yaw)
			break


func _near_target(p: Vector2, distance: float) -> bool:
	for t in targets:
		if p.distance_to(Vector2(t["node"].position.x, t["node"].position.z)) < distance:
			return true
	return false


func _is_clear(p: Vector2, yaw: float) -> bool:
	var h := world.ground_height(p.x, p.y)
	for i in 8:
		var q := p + Vector2.from_angle(TAU * i / 8.0) * 3.4
		var g := world.ground_height(q.x, q.y)
		if absf(g - h) > 0.8 or g < world.water_level + 0.05:
			return false
	if h < world.water_level + 0.05:
		return false
	var query := _box_query(p, h, yaw)
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _box_query(p: Vector2, h: float, yaw: float) -> PhysicsShapeQueryParameters3D:
	var box := BoxShape3D.new()
	box.size = Vector3(4.6, 2.6, 7.4)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, h + 1.9, p.y))
	return query


func _add_target(kind: String, p: Vector2, yaw: float) -> void:
	var node := Node3D.new()
	node.position = Vector3(p.x, world.ground_height(p.x, p.y), p.y)
	node.rotation.y = yaw
	_stage.add_child(node)
	var target := FpvVehicles.build(kind, node, _rng)
	target.merge({"kind": kind, "node": node, "at": p, "alive": true, "alert": 0.0, "sees": false, "look_in": _rng.randf() * 0.2, "wait": _rng.randf_range(0.6, 1.6), "burst": 0})
	var own: Array[RID] = []
	for body: StaticBody3D in node.find_children("*", "StaticBody3D", true, false):
		own.append(body.get_rid())
	target["own"] = own
	if target["gun"] != null:
		var sound := AudioStreamPlayer3D.new()
		sound.stream = load("res://assets/gun.wav")
		sound.unit_size = 14.0
		sound.max_distance = 260.0
		sound.max_polyphony = 3
		sound.pitch_scale = target["pitch"]
		node.add_child(sound)
		target["sound"] = sound
	targets.append(target)


# --- Flying -------------------------------------------------------------------

func _process(delta: float) -> void:
	_flash.light_energy = maxf(0.0, _flash.light_energy - delta * 34.0)
	if not active or drone == null:
		return
	if not _pending.is_empty():
		_pending_in -= delta
		if _pending_in <= 0.0:
			var now := _pending
			_pending = []
			for effect in now:
				effect.call()
	if _watching:
		_shake = maxf(0.0, _shake - delta * 1.1)
		var wobble := Vector3(sin(Time.get_ticks_msec() * 0.061), sin(Time.get_ticks_msec() * 0.083), 0.0) * _shake * 0.25
		drone.global_transform = _view.translated_local(wobble)


func _physics_process(delta: float) -> void:
	if drone == null or drone.paused:
		return
	if not active:
		_guard(delta)
		return
	for t in targets:
		if t["alive"] and t["spinner"] != null:
			t["spinner"].rotate_y(delta * 1.6)
	if drone.crashed_state:
		if not _shots.is_empty() or not missiles.is_empty():
			_clear_shots()
		return
	if not drone.armed:
		return
	_air_time += delta
	_defend(delta)
	_move_shots(delta)
	_move_missiles(delta)


# --- Enemy fire ---------------------------------------------------------------

## Outside of missions only soldiers shoot, and the hull recovers when they stop.
func _guard(delta: float) -> void:
	if drone.crashed_state or not drone.armed:
		if not _shots.is_empty():
			_clear_shots()
		_air_time = 0.0
		return
	if drone.flight_time < delta * 1.5 or _air_time == 0.0 and hull <= 0.0:  # a fresh drone
		hull = 100.0
		_air_time = 0.0
	_air_time += delta
	_since_hit += delta
	if _since_hit > 3.0:
		hull = minf(100.0, hull + PATCH_UP * delta)
	_move_shots(delta)


func can_be_shot() -> bool:
	return drone != null and drone.armed and not drone.crashed_state and not drone.paused and _air_time > CALM_START


## Where to aim so that a rifle bullet meets the drone.
func lead(from: Vector3) -> Vector3:
	return drone.position + drone.velocity * (from.distance_to(drone.position) / RIFLE_SPEED)


func rifle_shot(from: Vector3, at: Vector3) -> void:
	if _shots.size() >= _tracers.instance_count:
		return
	# A fast drone is hard to follow.
	var spread := 0.022 + minf(drone.velocity.length(), 30.0) * 0.0011
	var dir := (at - from).normalized()
	dir = (dir + Vector3(_rng.randfn(0.0, spread), _rng.randfn(0.0, spread), _rng.randfn(0.0, spread))).normalized()
	_shots.append({"at": from, "vel": dir * RIFLE_SPEED, "life": 1.2, "fuse": INF, "damage": RIFLE_DAMAGE if drone.strike != null else RIFLE_DAMAGE_CALM, "own": _nobody, "from": from, "look": _tracer_look("rifle")})
	_flash_at(from, false, 0.34)
	var player := _rifles[_round % _rifles.size()]
	player.global_position = from
	player.pitch_scale = _rng.randf_range(1.35, 1.5)
	player.play()


func _clear_shots() -> void:
	_shots.clear()
	for m in missiles:
		m["node"].queue_free()
	missiles.clear()
	if _tracers != null:
		_tracers.visible_instance_count = 0


## The closest gunners that can see the drone track it, lead it and shoot.
func _defend(delta: float) -> void:
	var gunners := targets.filter(func(t: Dictionary) -> bool: return t["alive"] and t["gun"] != null)
	gunners.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["node"].position.distance_squared_to(drone.position) < b["node"].position.distance_squared_to(drone.position))
	var shooters := 0
	for t: Dictionary in gunners:
		t["alert"] = maxf(0.0, t["alert"] - delta)
		var turret: Node3D = t["turret"]
		var from := turret.global_position + Vector3.UP * 0.4
		var distance := from.distance_to(drone.position)
		var is_sam: bool = t["weapon"] == "missile"
		if distance > (MISSILE_RANGE if is_sam else GUN_RANGE):
			t["sees"] = false
			continue
		t["look_in"] -= delta
		if t["look_in"] <= 0.0:
			t["look_in"] = 0.2
			var ray := PhysicsRayQueryParameters3D.create(from, drone.position)
			ray.exclude = t["own"]
			t["sees"] = get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
		if not t["sees"] or shooters >= MAX_SHOOTERS and not is_sam:
			t["burst"] = 0
			continue
		if not is_sam:
			shooters += 1
		var speed: float = t["speed"]
		var aim := drone.position + drone.velocity * (0.0 if is_sam else distance / speed)
		var aligned := _aim(t, aim, delta)
		t["wait"] -= delta
		if t["wait"] > 0.0 or not aligned or _air_time < CALM_START:
			continue
		if t["burst"] <= 0:
			t["burst"] = t["rounds"]
		t["burst"] -= 1
		t["wait"] = t["gap"] if t["burst"] > 0 else t["reload"] * _rng.randf_range(0.8, 1.3)
		t["alert"] = 0.9
		_fire(t, aim)


## Turns turret and gun towards a point; true once they are on it.
func _aim(t: Dictionary, at: Vector3, delta: float) -> bool:
	var turret: Node3D = t["turret"]
	var gun: Node3D = t["gun"]
	var local: Vector3 = turret.get_parent().global_transform.affine_inverse() * at - turret.position
	var yaw := atan2(-local.x, -local.z)
	turret.rotation.y = rotate_toward(turret.rotation.y, yaw, delta * 2.6)
	var rise := atan2(local.y - gun.position.y, Vector2(local.x, local.z).length())
	var pitch := clampf(rise, -0.12, t["max_pitch"])
	gun.rotation.x = rotate_toward(gun.rotation.x, pitch, delta * 2.6)
	return absf(angle_difference(turret.rotation.y, yaw)) < 0.09 and absf(gun.rotation.x - rise) < 0.12


func _fire(t: Dictionary, aim: Vector3) -> void:
	var muzzles: Array = t["muzzles"]
	var muzzle: Vector3 = t["gun"].global_transform * (muzzles[t["burst"] % muzzles.size()] as Vector3)
	t["sound"].play()
	if t["weapon"] == "missile":
		_launch_missile(muzzle, (aim - muzzle).normalized())
		return
	var spread: float = t["spread"]
	var dir := (aim - muzzle).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir)
	dir = (dir + side * _rng.randfn(0.0, spread) + up * _rng.randfn(0.0, spread)).normalized()
	var fuse := INF
	if t["weapon"] == "flak":
		fuse = muzzle.distance_to(aim) / float(t["speed"]) * _rng.randf_range(0.93, 1.06)
	if _shots.size() < _tracers.instance_count:
		_shots.append({"at": muzzle, "vel": dir * float(t["speed"]), "life": 2.2, "fuse": fuse, "damage": t["damage"], "own": t["own"], "from": muzzle, "look": _tracer_look(t["weapon"])})
	_flash_at(muzzle, t["weapon"] == "flak")


## Width and colour of a round: every third is a bright tracer, shells are thicker.
func _tracer_look(weapon: String) -> Array:
	_round += 1
	if weapon == "flak":
		return [0.055, Color(1.0, 0.50, 0.20)]
	return [0.026, Color(1.0, 0.46, 0.16)] if _round % 3 == 0 else [0.016, Color(0.34, 0.24, 0.15)]


## Dust and a few sparks where a round lands.
func _impact(at: Vector3) -> void:
	if at.distance_to(drone.position) > 60.0:
		return
	_burst(at, 4, 0.7, 1.6, 0.55, [Color(0.55, 0.52, 0.47, 0.7), Color(0.5, 0.48, 0.44, 0.45), Color(0.5, 0.48, 0.44, 0.0)], 0.3, false)
	_chunks(at, 5, 0.35, 7.0, Vector3(0.012, 0.012, 0.09), Color(1.0, 0.72, 0.35), true)


## Used by the crash scene.
func sparks(at: Vector3, size: float) -> void:
	_chunks(at, int(34 * size) + 3, 0.6, 5.5 * size + 1.5, Vector3(0.006, 0.006, 0.05), Color(1.0, 0.72, 0.35), true)
	_burst(at, int(9 * size) + 2, 1.3, 1.3 * size + 0.4, 0.5, [Color(0.55, 0.52, 0.48, 0.75), Color(0.5, 0.48, 0.45, 0.4), Color(0.5, 0.48, 0.45, 0.0)], 0.35, false)


func wisp(at: Vector3) -> void:
	_burst(at + Vector3.UP * 0.03, 1, 1.7, 0.12, 0.26, [Color(0.30, 0.29, 0.28, 0.0), Color(0.34, 0.33, 0.32, 0.42), Color(0.5, 0.5, 0.5, 0.0)], 0.75, false, 0.02)


func splash(at: Vector3) -> void:
	_burst(at, 30, 0.9, 4.5, 0.45, [Color(0.85, 0.9, 0.92, 0.9), Color(0.8, 0.86, 0.9, 0.6), Color(0.8, 0.86, 0.9, 0.0)], -9.0, false)


func _flash_at(at: Vector3, big: bool, small := 0.7) -> void:
	var p := _emitter(at, 5, 0.09)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * (1.5 if big else small)
	quad.material = _sprite_material(true)
	p.mesh = quad
	p.initial_velocity_max = 1.0
	p.angle_max = 360.0
	p.color = Color(1.9, 1.4, 0.7)
	_launch(p)


func _move_shots(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	var i := 0
	while i < _shots.size():
		var shot := _shots[i]
		var from: Vector3 = shot["at"]
		var to: Vector3 = from + shot["vel"] * delta
		shot["life"] -= delta
		shot["fuse"] -= delta
		var gone: bool = shot["life"] <= 0.0 or to.y < drone.world.ground_height(to.x, to.z)
		var near := Geometry3D.get_closest_point_to_segment(drone.position, from, to)
		if shot["fuse"] < INF:
			# Flak bursts around the drone; closer is worse.
			if shot["fuse"] <= 0.0 or near.distance_to(drone.position) < 1.0:
				var gap := near.distance_to(drone.position)
				_burst(near, 9, 1.3, 3.0, 1.7, [Color(0.16, 0.15, 0.14, 0.9), Color(0.22, 0.21, 0.2, 0.7), Color(0.4, 0.4, 0.4, 0.0)], 0.4, false)
				if gap < 3.4:
					_damage(float(shot["damage"]) * (1.0 - gap / 4.5), near)
				gone = true
		elif near.distance_to(drone.position) < 0.42:
			_damage(shot["damage"], near)
			gone = true
		if not gone:
			var ray := PhysicsRayQueryParameters3D.create(from, to)
			ray.exclude = shot["own"]
			var hit := space.intersect_ray(ray)
			gone = not hit.is_empty()
			if gone:
				_impact(hit["position"])
		if drone.crashed_state:
			return
		if gone:
			_shots.remove_at(i)
			continue
		shot["at"] = to
		var long := minf(shot["vel"].length() * EXPOSURE, to.distance_to(shot["from"]))
		var turn := Basis.looking_at(shot["vel"], Vector3.UP if absf(shot["vel"].normalized().y) < 0.98 else Vector3.RIGHT)
		_tracers.set_instance_transform(i, Transform3D(turn.scaled_local(Vector3(shot["look"][0], shot["look"][0], maxf(long, 0.05))), to))
		_tracers.set_instance_color(i, shot["look"][1])
		i += 1
	_tracers.visible_instance_count = _shots.size()


func _launch_missile(at: Vector3, dir: Vector3) -> void:
	var node := Node3D.new()
	_stage.add_child(node)
	node.position = at
	FpvVehicles.build_missile(node)
	var trail := _emitter(Vector3(0, 0, 0.8), 60, 1.4)
	trail.one_shot = false
	trail.explosiveness = 0.0
	trail.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 1.1
	quad.material = _sprite_material(false)
	trail.mesh = quad
	trail.initial_velocity_max = 0.6
	trail.gravity = Vector3.UP * 0.3
	trail.angle_max = 360.0
	trail.color_ramp = _color_over_life([Color(1.5, 1.1, 0.7, 0.95), Color(0.8, 0.8, 0.8, 0.5), Color(0.8, 0.8, 0.8, 0.0)])
	node.add_child(trail)
	var sound := AudioStreamPlayer3D.new()
	var wav := load("res://assets/missile_loop.wav") as AudioStreamWAV
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = int(round(wav.get_length() * wav.mix_rate))
	sound.stream = wav
	sound.unit_size = 10.0
	node.add_child(sound)
	sound.play()
	missiles.append({"node": node, "dir": (dir + Vector3.UP * 0.35).normalized(), "life": MISSILE_LIFE, "beep": 0.0})


func _move_missiles(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	for i in range(missiles.size() - 1, -1, -1):
		var m := missiles[i]
		var node: Node3D = m["node"]
		var to_drone := drone.position - node.position
		var want := to_drone.normalized()
		var angle: float = m["dir"].angle_to(want)
		if angle > 0.001:
			m["dir"] = m["dir"].slerp(want, minf(1.0, MISSILE_TURN * delta / angle)).normalized()
		var next: Vector3 = node.position + m["dir"] * MISSILE_SPEED * delta
		m["life"] -= delta
		m["beep"] -= delta
		if m["beep"] <= 0.0:
			m["beep"] = clampf(to_drone.length() / 90.0, 0.10, 0.6)
			_lock_sound.play()
		var hit_wall: bool = not space.intersect_ray(PhysicsRayQueryParameters3D.create(node.position, next)).is_empty() and m["life"] < MISSILE_LIFE - 0.4
		var close: bool = to_drone.length() < 1.7
		node.position = next
		node.look_at(next + m["dir"], Vector3.UP if absf(m["dir"].y) < 0.98 else Vector3.RIGHT)
		if close or hit_wall or m["life"] <= 0.0 or next.y < world.ground_height(next.x, next.z):
			missiles.remove_at(i)
			_explosion(next, 0.6)
			_boom.pitch_scale = 1.5
			_boom.play()
			node.queue_free()
			if close:
				_damage(55.0, next)
				if drone.crashed_state:
					return


func _damage(amount: float, from: Vector3) -> void:
	hull = maxf(0.0, hull - amount)
	_since_hit = 0.0
	_hit_sound.pitch_scale = _rng.randf_range(0.85, 1.2)
	_hit_sound.play()
	# Knocks the drone about.
	var push := (drone.position - from).normalized()
	drone.velocity += push * amount * 0.05
	drone.angular_velocity += Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()) * amount * 0.09
	drone_hit.emit(amount)
	if hull <= 0.0:
		drone.trigger("You were shot down")


func next_drone() -> void:
	_watching = false
	hull = 100.0
	_air_time = 0.0


func alive_count() -> int:
	return targets.size() - destroyed


## Blows up at the drone's position. Returns how many targets it took out.
func detonate(at: Vector3, heading: Vector3) -> int:
	drones_left -= 1
	last_hits = 0
	var blasts: Array = [[at, BLAST]]
	while not blasts.is_empty():
		var blast: Array = blasts.pop_back()
		for t in targets:
			if not t["alive"] or _hull_distance(t, blast[0]) > blast[1]:
				continue
			_destroy(t)
			if t["kind"] == "FUEL":
				blasts.append([t["node"].position + Vector3.UP, FUEL_BLAST])
	_pending_in = BLIND
	_pending.append(func() -> void:
		_explosion(at, 1.0 + 0.5 * mini(last_hits, 2))
		_boom.pitch_scale = _rng.randf_range(0.9, 1.08)
		_boom.play()
		_flash.position = at + Vector3.UP * 1.5
		_flash.light_energy = 16.0
		_shake = 1.0)
	_watch(at, heading)
	return last_hits


func is_over() -> bool:
	return targets.is_empty() or alive_count() == 0 or drones_left <= 0


func finish() -> void:
	_watching = false
	var won := alive_count() == 0
	if won:
		score += drones_left * DRONE_BONUS
	mission_over.emit(won)


func _hull_distance(t: Dictionary, at: Vector3) -> float:
	var half: Vector3 = t["half"]
	var local: Vector3 = t["node"].global_transform.affine_inverse() * at - Vector3.UP * half.y
	return (local - local.clamp(-half, half)).length()


func _destroy(t: Dictionary) -> void:
	t["alive"] = false
	destroyed += 1
	last_hits += 1
	score += t["points"]
	t["alert"] = 0.0
	var node: Node3D = t["node"]
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = _burnt
	node.rotate_object_local(Vector3.BACK, _rng.randf_range(-0.16, 0.16))
	node.position.y -= 0.12
	var place := node.position
	_pending.append(func() -> void:
		_explosion(place + Vector3.UP, 1.6 if t["kind"] == "FUEL" else 1.15)
		_smoke_column(place + Vector3.UP * 1.2))


## Outside view of the hit, from where the drone came, kept out of walls.
func _watch(at: Vector3, heading: Vector3) -> void:
	var back := Vector3(-heading.x, 0.0, -heading.z)
	back = back.normalized() if back.length() > 0.5 else Vector3.BACK
	var focus := at + Vector3.UP * 1.0
	var eye := focus + back * 15.0 + Vector3.UP * 6.0
	var ray := PhysicsRayQueryParameters3D.create(focus + back * 1.2 + Vector3.UP, eye)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty() and focus.distance_to(hit["position"]) > 4.0:
		eye = focus.lerp(hit["position"], 0.9)
	eye.y = maxf(eye.y, world.ground_height(eye.x, eye.z) + 2.0)
	_view = Transform3D(Basis.IDENTITY, eye).looking_at(focus, Vector3.UP)
	drone.camera.rotation = Vector3.ZERO
	_shake = 0.0
	_watching = true


# --- Effects ------------------------------------------------------------------

func _explosion(at: Vector3, size: float) -> void:
	_burst(at + Vector3.UP * 0.8, 34, 3.4, 9.0 * size, 4.2 * size, [Color(0.35, 0.32, 0.30, 0.0), Color(0.42, 0.40, 0.38, 0.8), Color(0.62, 0.62, 0.62, 0.0)], 1.6, false)
	_burst(at + Vector3.UP * 0.5, 44, 1.0, 13.0 * size, 3.0 * size, [Color(1.9, 1.7, 1.15), Color(1.7, 0.75, 0.20, 0.95), Color(0.30, 0.13, 0.07, 0.0)], 2.5, true)
	# Sparks and flying scrap.
	_chunks(at, 46, 1.1, 24.0 * size, Vector3(0.05, 0.05, 0.4), Color(1.0, 0.7, 0.3), true)
	_chunks(at, 26, 2.2, 14.0 * size, Vector3(0.24, 0.10, 0.32), Color(0.08, 0.075, 0.07), false)


func _emitter(at: Vector3, amount: int, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = at
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 85.0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func _launch(p: CPUParticles3D) -> void:
	(_stage if _stage != null else self).add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


func _sprite_material(glow: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.render_priority = 2 if glow else 1  # fire in front of smoke
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = load("res://assets/tex/puff.png")
	mat.billboard_keep_scale = true
	return mat


func _color_over_life(colors: Array) -> Gradient:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	ramp.colors = PackedColorArray(colors)
	return ramp


func _burst(at: Vector3, amount: int, life: float, speed: float, size: float, colors: Array, rise: float, glow: bool, spot := 0.0) -> void:
	var p := _emitter(at, amount, life)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	quad.material = _sprite_material(glow)
	p.mesh = quad
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = spot if spot > 0.0 else minf(0.9, size * 0.5)
	p.initial_velocity_min = speed * 0.15
	p.initial_velocity_max = speed
	p.damping_min = speed * 0.9
	p.damping_max = speed * 1.4
	p.gravity = Vector3.UP * rise
	p.angle_max = 360.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(0.3, 0.9))
	grow.add_point(Vector2(1.0, 1.0))
	p.scale_amount_curve = grow
	p.color_ramp = _color_over_life(colors)
	_launch(p)


func _chunks(at: Vector3, amount: int, life: float, speed: float, size: Vector3, color: Color, glow: bool) -> void:
	var p := _emitter(at, amount, life)
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if glow:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box.material = mat
	p.mesh = box
	p.particle_flag_align_y = false
	p.initial_velocity_min = speed * 0.3
	p.initial_velocity_max = speed
	p.gravity = Vector3.DOWN * 14.0
	p.angle_max = 360.0
	p.angular_velocity_max = 500.0
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.2
	_launch(p)


func _smoke_column(at: Vector3) -> void:
	var p := _emitter(at, 26, 5.0)
	p.one_shot = false
	p.explosiveness = 0.0
	p.spread = 14.0
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 3.0
	quad.material = _sprite_material(false)
	p.mesh = quad
	p.initial_velocity_min = 1.8
	p.initial_velocity_max = 3.2
	p.gravity = Vector3(0.5, 0.3, 0.2)
	p.angle_max = 360.0
	var grow := Curve.new()
	grow.max_value = 2.0
	grow.add_point(Vector2(0.0, 0.3))
	grow.add_point(Vector2(1.0, 1.8))
	p.scale_amount_curve = grow
	p.color_ramp = _color_over_life([Color(0.20, 0.18, 0.17, 0.0), Color(0.28, 0.26, 0.25, 0.7), Color(0.55, 0.55, 0.55, 0.0)])
	_stage.add_child(p)
