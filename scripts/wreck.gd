class_name FpvWreck
extends Node3D

## A crash seen from outside: the drone tumbles, sheds propellers, battery and an arm,
## bounces off walls and ground and comes to rest smoking.

const SLOW := 0.7  # a little slow motion
const CUT := 0.45  # seconds of broken picture before the outside view
const FOV := 40.0
const FALL := 9.8

var drone: FpvDrone
var effects: FpvStrike  # lends its smoke and sparks
var active: bool = false
var time: float = 0.0

var _parts: Array[Dictionary] = []
var _eye := Vector3.ZERO
var _aim := Vector3.ZERO
var _outside: bool = false
var _smoke_in: float = 0.0
var _wet: bool = false
var _rng := RandomNumberGenerator.new()


func begin() -> void:
	clear()
	active = true
	time = 0.0
	_outside = false
	_smoke_in = 0.0
	_wet = drone.position.y < drone.world.water_level + 0.3
	var at := drone.position
	var turn := Basis(drone.orientation)
	var speed := drone.impact_velocity
	# Thrown back from whatever it hit, with much of the energy gone.
	var normal := _wall_normal(at, speed)
	var back := speed.bounce(normal).limit_length(16.0) * 0.36 + normal * 1.3
	if _wet:
		back = Vector3(speed.x, 0.0, speed.z).limit_length(10.0) * 0.2
	back.y = maxf(back.y, 0.4) if not _wet else -0.5
	_add(_frame(), at, turn, back, 7.0, 0.075)
	for i in 4:
		var side := Vector3(-0.11 if i % 2 == 0 else 0.11, 0.045, -0.11 if i < 2 else 0.11)
		_add(_prop(), at + turn * side, turn, back + turn * side * 26.0 + _spray(2.6), 32.0, 0.012)
	_add(_battery(), at + turn * Vector3(0, 0.05, 0.02), turn, back * 0.8 + _spray(1.6), 11.0, 0.022)
	_add(_arm(), at + turn * Vector3(0.1, 0, -0.1), turn, back + _spray(3.0), 20.0, 0.015)
	for i in 5:
		_add(_shard(), at, turn, back * 1.2 + _spray(4.0), 30.0, 0.008)
	_pick_view(at, speed, normal)
	if _wet:
		effects.splash(Vector3(at.x, drone.world.water_level, at.z))
	else:
		effects.sparks(at, 1.0)


func clear() -> void:
	active = false
	_outside = false
	for part in _parts:
		part["node"].queue_free()
	_parts.clear()


func _spray(speed: float) -> Vector3:
	return Vector3(_rng.randfn(), absf(_rng.randfn()) * 0.8, _rng.randfn()) * speed * 0.5


func _add(node: Node3D, at: Vector3, turn: Basis, speed: Vector3, spin: float, radius: float) -> void:
	add_child(node)
	node.global_transform = Transform3D(turn, at)
	_parts.append({"node": node, "speed": speed, "axis": Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized(), "spin": spin * _rng.randf_range(0.7, 1.3), "radius": radius, "rest": false, "hits": 0})


func _wall_normal(at: Vector3, speed: Vector3) -> Vector3:
	if speed.length() > 0.5:
		var way := speed.normalized()
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at - way * 0.5, at + way * 0.8))
		if not hit.is_empty() and hit["normal"].length() > 0.5:
			return hit["normal"]
	return Vector3.UP


## Tries places around the crash until one has a clear view of it.
func _pick_view(at: Vector3, speed: Vector3, normal: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	var out := Vector3(normal.x, 0.0, normal.z)
	if out.length() < 0.3:
		out = Vector3(-speed.x, 0.0, -speed.z)
	out = out.normalized() if out.length() > 0.3 else Vector3.BACK
	var best := at + out * 1.6 + Vector3.UP * 0.8
	var best_gap := -1.0
	for angle: float in [0.7, -0.7, 0.2, 1.3, -1.3, 2.1, -2.1, PI]:
		var eye := at + out.rotated(Vector3.UP, angle) * 1.25 + Vector3.UP * 1.35
		eye.y = maxf(eye.y, maxf(_floor(eye), drone.world.water_level) + 1.1)
		var from := at + normal * 0.25
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, eye))
		var gap := from.distance_to(eye) if hit.is_empty() else from.distance_to(hit["position"]) - 0.3
		if gap > best_gap + 0.05:
			best_gap = gap
			best = from + (eye - from).normalized() * maxf(gap, 0.5)
		if hit.is_empty():
			break
	_eye = best
	_aim = at


func _floor(p: Vector3) -> float:
	return maxf(drone.world.ground_height(p.x, p.z), drone.world.water_level - 0.6)


func _physics_process(delta: float) -> void:
	if not active:
		return
	time += delta
	var step := delta * SLOW
	var space := get_world_3d().direct_space_state
	for part in _parts:
		if not part["rest"]:
			_fall(part, step, space)
	var body: Node3D = _parts[0]["node"]
	_smoke_in -= delta
	if not _wet and _smoke_in <= 0.0 and time < 9.0:
		_smoke_in = 0.10
		effects.wisp(body.global_position)
	if time < CUT:
		# Still on board: the picture spins with the frame.
		drone.global_transform = body.global_transform
		return
	_outside = true
	_aim = _aim.lerp(body.global_position, 1.0 - exp(-delta * 9.0))
	# Follow a wreck that tumbles away, as long as nothing gets in between.
	var gap := _eye - body.global_position
	if gap.length() > 2.0:
		var closer := body.global_position + (Vector3(gap.x, 0.0, gap.z).normalized() * 1.2 + Vector3.UP * 1.45)
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(body.global_position + Vector3.UP * 0.1, closer)).is_empty():
			_eye = _eye.lerp(closer, 1.0 - exp(-delta * 3.0))
	var shake := maxf(0.0, 0.9 - time) * 0.02
	var eye := _eye + Vector3(sin(time * 61.0), sin(time * 47.0), 0.0) * shake + (_aim - _eye).normalized() * minf(time - CUT, 2.5) * 0.16
	if eye.distance_to(_aim) > 0.2:
		drone.global_transform = Transform3D(Basis.IDENTITY, eye).looking_at(_aim, Vector3.UP)
	drone.camera.basis = Basis.IDENTITY
	drone.camera.fov = FOV


func _fall(part: Dictionary, step: float, space: PhysicsDirectSpaceState3D) -> void:
	var node: Node3D = part["node"]
	var radius: float = part["radius"]
	var speed: Vector3 = part["speed"]
	var from := node.global_position
	var under := from.y < drone.world.water_level + 0.03
	if not under:
		speed += Vector3.DOWN * FALL * step
	else:
		# Carbon and plastic bob at the surface for a while, the rest sinks.
		var drift := Vector3.DOWN * 0.3
		if radius != 0.022:
			drift = Vector3.UP * clampf((drone.world.water_level + 0.03 - from.y) * 8.0, 0.0, 0.8)
		speed = speed.lerp(drift, 1.0 - exp(-step * 9.0))
		part["spin"] *= exp(-step * 3.0)
	var to := from + speed * step
	var normal := Vector3.ZERO
	var way := (to - from).normalized()
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to + way * radius))
	if not hit.is_empty() and hit["normal"].length() > 0.5:
		normal = hit["normal"]
		to = hit["position"] + normal * radius
	var ground := drone.world.ground_height(to.x, to.z) + radius
	if to.y < ground:
		to.y = ground
		normal = Vector3.UP
	if normal != Vector3.ZERO:
		var into := speed.dot(normal)
		if into < 0.0:
			if into < -1.6 and part == _parts[0]:
				effects.sparks(to, 0.35)
			speed = (speed - normal * into) * 0.72 - normal * into * 0.34
			part["axis"] = (part["axis"] + normal.cross(speed) * 0.5 + Vector3.ONE * 0.001).normalized()
			part["spin"] = minf(part["spin"] * 0.62, speed.length() / maxf(radius, 0.05) * 0.6)
			part["hits"] += 1
		if normal.y > 0.6 and speed.length() < 0.45:
			_settle(part, normal)
	node.global_position = to
	node.global_basis = (Basis(part["axis"], part["spin"] * step) * node.global_basis).orthonormalized()
	part["speed"] = speed


## Lies down flat on whatever side is closest to the ground.
func _settle(part: Dictionary, normal: Vector3) -> void:
	part["rest"] = true
	var node: Node3D = part["node"]
	var up := node.global_basis.y
	var goal := normal if up.dot(normal) > -0.2 else -normal
	var turn := Basis(Quaternion(up, goal)) * node.global_basis
	create_tween().tween_property(node, "quaternion", turn.orthonormalized().get_rotation_quaternion(), 0.16)


# --- The parts ----------------------------------------------------------------

func _node(kit: MeshKit, heat: float) -> Node3D:
	var node := Node3D.new()
	kit.commit(node, FpvVehicles.plain(heat))
	return node


func _frame() -> Node3D:
	var kit := MeshKit.new()
	var carbon := Color(0.035, 0.037, 0.04)
	for s: float in [-1.0, 1.0]:
		kit.box(Vector3.ZERO, Vector3(0.022, 0.006, 0.31), carbon, Basis(Vector3.UP, s * PI * 0.25), false)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			if x > 0.0 and z < 0.0:
				continue  # this one broke off
			kit.tube(Transform3D(Basis.IDENTITY, Vector3(x * 0.11, 0.003, z * 0.11)), 0.02, 0.014, 0.013, 0.0, 12, 1, 1.0, Color(0.30, 0.31, 0.34), {}, true, false)
			kit.tube(Transform3D(Basis.IDENTITY, Vector3(x * 0.11, 0.023, z * 0.11)), 0.008, 0.005, 0.005, 0.0, 8, 1, 1.0, Color(0.55, 0.10, 0.10), {}, true, false)
	kit.box(Vector3(0, 0.004, 0), Vector3(0.04, 0.006, 0.17), carbon, Basis.IDENTITY, false)
	kit.box(Vector3(0, 0.032, 0), Vector3(0.038, 0.004, 0.16), carbon, Basis.IDENTITY, false)
	for x: float in [-0.016, 0.016]:
		for z: float in [-0.07, 0.0, 0.07]:
			kit.box(Vector3(x, 0.018, z), Vector3(0.005, 0.026, 0.005), Color(0.45, 0.10, 0.10), Basis.IDENTITY, false)
	kit.box(Vector3(0, 0.016, 0.005), Vector3(0.028, 0.012, 0.036), Color(0.05, 0.16, 0.09), Basis.IDENTITY, false)
	kit.box(Vector3(0, 0.02, -0.078), Vector3(0.022, 0.022, 0.02), Color(0.10, 0.10, 0.11), Basis(Vector3.RIGHT, 0.35), false)
	kit.box(Vector3(0, 0.024, -0.090), Vector3(0.012, 0.012, 0.008), Color(0.02, 0.03, 0.05), Basis(Vector3.RIGHT, 0.35), false)
	for s: float in [-1.0, 1.0]:
		kit.beam(Vector3(0, 0.03, 0.075), Vector3(s * 0.035, 0.075, 0.12), 0.003, Color(0.08, 0.08, 0.08), false)
	return _node(kit, 0.95)


func _prop() -> Node3D:
	var kit := MeshKit.new()
	var red := Color(0.62, 0.07, 0.07)
	kit.box(Vector3.ZERO, Vector3(0.012, 0.007, 0.012), red, Basis.IDENTITY, false)
	for k in 3:
		if k == 2 and _rng.randf() < 0.6:
			continue  # snapped blade
		var turn := Basis(Vector3.UP, TAU * k / 3.0)
		kit.box(turn * Vector3(0.032, 0, 0), Vector3(0.056, 0.0018, 0.014), red, turn * Basis(Vector3.RIGHT, 0.35), false)
	return _node(kit, 0.55)


func _battery() -> Node3D:
	var kit := MeshKit.new()
	kit.box(Vector3.ZERO, Vector3(0.036, 0.034, 0.085), Color(0.13, 0.20, 0.36), Basis.IDENTITY, false)
	kit.box(Vector3.ZERO, Vector3(0.038, 0.036, 0.018), Color(0.75, 0.76, 0.78), Basis.IDENTITY, false)
	for x: float in [-0.006, 0.006]:
		kit.beam(Vector3(x, 0.01, 0.042), Vector3(x * 2.0, 0.018, 0.085), 0.004, Color(0.6, 0.06, 0.06) if x > 0.0 else Color(0.03, 0.03, 0.03), false)
	return _node(kit, 1.0)


func _arm() -> Node3D:
	var kit := MeshKit.new()
	kit.box(Vector3.ZERO, Vector3(0.022, 0.006, 0.08), Color(0.035, 0.037, 0.04), Basis.IDENTITY, false)
	kit.tube(Transform3D(Basis.IDENTITY, Vector3(0, 0.003, -0.032)), 0.02, 0.014, 0.013, 0.0, 12, 1, 1.0, Color(0.30, 0.31, 0.34), {}, true, false)
	return _node(kit, 1.0)


func _shard() -> Node3D:
	var kit := MeshKit.new()
	kit.box(Vector3.ZERO, Vector3(_rng.randf_range(0.01, 0.035), 0.003, _rng.randf_range(0.006, 0.016)), Color(0.05, 0.05, 0.055) if _rng.randf() < 0.5 else Color(0.62, 0.07, 0.07), Basis.IDENTITY, false)
	return _node(kit, 0.5)
