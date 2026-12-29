class_name FpvDrone
extends Node3D

## Custom quadcopter flight model: motor lag, prop unloading at speed, per-axis air
## drag, rotor grip and prop wash. Runs on the fixed physics tick, no rigid body.

signal crashed(reason: String)
signal gate_passed(index: int, total: int)
signal lap_completed(lap_time: float, best_time: float)
signal battery_depleted()
signal range_warning()
signal bumped(strength: float)

## Everything the in-game PHYSICS panel can change: [property, label, min, max, step].
const TUNING := [
	["gravity_scale", "Gravity", 0.2, 2.0, 0.05],
	["air_density", "Air density", 0.0, 2.5, 0.025],
	["motor_power", "Motor power", 0.5, 1.6, 0.05],
	["rotor_brake", "Rotor brake", 0.2, 2.0, 0.05],
	["air_grip", "Air grip", 0.0, 3.0, 0.05],
	["prop_load", "Prop load", 0.0, 1.5, 0.05],
	["drag_scale", "Air resistance", 0.0, 3.0, 0.05],
	["rotation_damping", "Rotation damping", 0.2, 3.0, 0.05],
	["max_rate_deg", "Max rate (deg/s)", 200.0, 1100.0, 10.0],
	["camera_tilt_deg", "Camera tilt", 0.0, 60.0, 1.0],
	["motion_blur", "Motion blur", 0.0, 2.0, 0.05],
]

const EARTH_GRAVITY := 9.81
const SEA_LEVEL_DENSITY := 1.225
const MAX_THRUST := 72.0  # m/s^2 with fresh props, about 7:1 like a light 5" quad
const PITCH_SPEED := 75.0  # m/s at which the props stop biting at full rpm
const STRIKE_TILT_DEG := 55.0  # steeper dives in kamikaze mode
const EASY_SPEED := 15.0
const EASY_BOOST := 1.35
const EASY_CLIMB := 8.0
const EASY_GRIP := 3.5  # how fast the drone follows the sticks
const EASY_CRASH := 16.0  # only a boosted head-on hit breaks it
const BOOST_PUSH := 5.5  # extra m/s^2 in ANGLE
const BOOST_POWER := 1.25  # extra thrust in ACRO
const IDLE_ROTOR := 0.06
const BODY_DRAG := Vector3(0.020, 0.045, 0.016)  # side, top, front

@export var gravity_scale: float = 1.3
@export var air_density: float = 1.225
@export var motor_power: float = 1.0
@export var rotor_brake: float = 1.0
@export var air_grip: float = 1.0
@export var prop_load: float = 1.0
@export var drag_scale: float = 1.0
@export var rotation_damping: float = 1.0
@export var max_rate_deg: float = 650.0
@export var camera_tilt_deg: float = 20.0:
	set(value):
		camera_tilt_deg = value
		_aim_camera()
@export var motion_blur: float = 1.0

@export var rate_expo: float = 0.35
@export var angle_max_tilt_deg: float = 38.0
@export var angle_level_gain: float = 9.0
@export var angle_yaw_rate_deg: float = 130.0
@export var angle_climb_speed: float = 6.0
@export var camera_fov: float = 95.0  # vertical, before the fisheye lens
const CRASH_SPEED := 7.5
var crash_speed: float = CRASH_SPEED
@export var body_radius: float = 0.2
@export var battery_drain_idle: float = 0.15
@export var battery_drain_throttle: float = 0.75

var orientation: Quaternion = Quaternion.IDENTITY
var velocity: Vector3 = Vector3.ZERO
var angular_velocity: Vector3 = Vector3.ZERO  # body frame: pitch up, yaw left, roll left
var throttle_smooth: float = 0.0
var boost: float = 0.0  # 0..1, eased
var rotor: float = 0.0  # average motor speed, 0..1
var armed: bool = false
var paused: bool = false
var angle_mode: bool = true
## EASY: fly where you look, stop when you let go. Overrides ANGLE and ACRO.
var easy: bool = false:
	set(value):
		easy = value
		_look = Vector2(Basis(orientation).get_euler().y, 0.0)
		_dip = 0.0
		angular_velocity = Vector3.ZERO
		_aim_camera()
var _look: Vector2 = Vector2.ZERO  # aimed view: yaw, pitch
var _dip: float = 0.0  # ANGLE: slow part of the body pitch, taken out of the view
var _lean: float = 0.0
var battery: float = 100.0
var crashed_state: bool = false
var flight_time: float = 0.0
var lap_time: float = 0.0
var best_time: float = 0.0
var gate_index: int = 0
var gates: Array[Dictionary] = []

var control: FlightInput
var world: FpvWorld
var camera: Camera3D
var strike: FpvStrike  # set while kamikaze mode is on
var guard: FpvStrike  # the same, but always set: soldiers shoot in every mode
var impact_velocity: Vector3 = Vector3.ZERO
var _prev_pos: Vector3 = Vector3.ZERO
var _rate_error: Vector3 = Vector3.ZERO
var _query: PhysicsShapeQueryParameters3D
var _warned: bool = false
var _safe_spots: Array[Vector4] = []
var _safe_timer: float = 0.0
var _motors: Array[AudioStreamPlayer] = []
var _wash: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _crash_sound: AudioStreamPlayer


func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.fov = camera_fov
	camera.near = 0.08
	camera.far = 1500.0
	_aim_camera()
	add_child(camera)
	camera.make_current()

	var sphere := SphereShape3D.new()
	sphere.radius = body_radius
	_query = PhysicsShapeQueryParameters3D.new()
	_query.shape = sphere
	_query.margin = 0.02

	for i in 4:
		_motors.append(_make_player("res://assets/motor_loop.wav", true))
	_wash = _make_player("res://assets/prop_wash.wav", true)
	_wind = _make_player("res://assets/wind_loop.wav", true)
	_crash_sound = _make_player("res://assets/crash.wav", false)
	reset()


func setup(p_control: FlightInput, p_world: FpvWorld) -> void:
	control = p_control
	world = p_world
	var none: Array[Dictionary] = []
	gates = world.gates if strike == null else none
	best_time = 0.0


func reset() -> void:
	position = world.spawn_position if world != null else Vector3(0.0, 1.2, 18.0)
	orientation = Quaternion(Vector3.UP, world.spawn_yaw if world != null else 0.0)
	quaternion = orientation
	_look = Vector2(Basis(orientation).get_euler().y, 0.0)
	_dip = 0.0
	_aim_camera()
	_lean = 0.0
	velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_pos = position
	throttle_smooth = 0.0
	rotor = 0.0
	boost = 0.0
	battery = 100.0
	crashed_state = false
	flight_time = 0.0
	lap_time = 0.0
	gate_index = 0
	armed = false
	paused = false
	_warned = false
	_safe_spots.clear()
	if control != null:
		control.reset_throttle()


## Free roam: carry on a little before the crash instead of back at the start.
func respawn() -> void:
	if _safe_spots.is_empty():
		reset()
		return
	var spot: Vector4 = _safe_spots[0]
	place(Vector3(spot.x, spot.y, spot.z), spot.w)


## A fresh drone at a given spot.
func place(at: Vector3, yaw_angle: float) -> void:
	reset()
	position = at
	_prev_pos = position
	orientation = Quaternion(Vector3.UP, yaw_angle)
	_look = Vector2(yaw_angle, 0.0)
	quaternion = orientation


## Remembers where the drone was up to three seconds ago, once per second.
func _remember_spot(delta: float) -> void:
	_safe_timer += delta
	if _safe_timer < 1.0:
		return
	_safe_timer = 0.0
	_safe_spots.append(Vector4(position.x, position.y + 0.3, position.z, Basis(orientation).get_euler().y))
	if _safe_spots.size() > 3:
		_safe_spots.pop_front()


func mode_name() -> String:
	return "EASY" if easy else ("ANGLE" if angle_mode else "ACRO")


func arm() -> void:
	if not crashed_state and battery > 0.0:
		armed = true
		paused = false
		# Started here, inside the click, so browsers allow the audio.
		for i in _motors.size():
			if not _motors[i].playing:
				_motors[i].play(0.23 * i)
		for player in [_wash, _wind]:
			if not player.playing:
				player.play()


func disarm() -> void:
	armed = false
	throttle_smooth = 0.0


func _physics_process(delta: float) -> void:
	if paused or crashed_state:
		_update_audio()
		return

	var stick := Vector3.ZERO  # pitch, yaw, roll
	var thr := 0.0
	if control != null:
		control.hover = _hover_power()
		control.poll(delta, angle_mode, easy)
		if armed and battery > 0.0:
			stick = Vector3(control.pitch, control.yaw, control.roll)
			thr = _altitude_hold_throttle(control.climb) if angle_mode else control.throttle
	throttle_smooth = thr
	var boosting := control != null and control.boost and armed
	boost = move_toward(boost, 1.0 if boosting else 0.0, delta * 4.0)
	camera.fov = camera_fov + 7.0 * boost

	if easy and armed:
		_fly_easy(delta)
	else:
		_rotate_body(stick, delta)
		_accelerate(stick, delta)
		_steady_camera(delta)
	_prev_pos = position
	_move(delta)

	flight_time += delta
	if armed:
		lap_time += delta
		if strike != null or not world.free_roam:
			battery = maxf(0.0, battery - (battery_drain_idle + rotor * battery_drain_throttle) * (1.0 + 0.8 * boost) * delta)
		if battery <= 0.0:
			armed = false
			battery_depleted.emit()
	if not crashed_state:
		_check_gates()
		if armed:
			_remember_spot(delta)
	_update_audio()


func _aim_camera() -> void:
	if camera != null:
		camera.rotation = Vector3(0.0 if easy else deg_to_rad(camera_tilt_deg), 0.0, 0.0)


func _is_aiming() -> bool:
	return angle_mode and not easy and control != null and control.is_mouse_pilot()


## ANGLE with a mouse: the view banks with the drone and dips when it leans into a move,
## then settles back on the aim, so the crosshair shows where the drone is heading.
func _steady_camera(delta: float) -> void:
	# Phones get the steady view too, except on a dive, where leaning is aiming.
	var thumbs := angle_mode and not easy and strike == null and control != null and control.touch_used and not control.pad_used
	if not _is_aiming() and not thumbs:
		_aim_camera()
		return
	var body := Basis(orientation)
	var euler := body.get_euler()
	_dip = lerpf(_dip, euler.x, 1.0 - exp(-delta * 1.8))
	var pitch := clampf(_look.y + (euler.x - _dip) * 0.6, -1.5, 1.5)
	camera.basis = body.inverse() * Basis.from_euler(Vector3(pitch, euler.y, euler.z))


## EASY mode: no tilt, drift or throttle to manage. The drone heads for a velocity.
func _fly_easy(delta: float) -> void:
	_look.x = wrapf(_look.x - control.look.x, -PI, PI)
	_look.y = clampf(_look.y + control.look.y, -1.45, 1.3)
	# A little lean for the feel of it; hits rattle the view.
	angular_velocity *= exp(-delta * 7.0)
	_lean = lerpf(_lean, -control.roll * 0.13 - control.look.x / delta * 0.04, 1.0 - exp(-delta * 7.0))
	var view := Basis.from_euler(Vector3(_look.y + angular_velocity.x * 0.03, _look.x, clampf(_lean, -0.25, 0.25) + angular_velocity.z * 0.05))
	orientation = view.get_rotation_quaternion()
	quaternion = orientation

	var aim := Basis.from_euler(Vector3(_look.y, _look.x, 0.0))
	var wanted := aim * Vector3(control.roll * 0.8, 0.0, control.pitch)
	wanted = wanted.limit_length(1.0) * EASY_SPEED * lerpf(1.0, EASY_BOOST, boost)
	wanted.y += control.climb * EASY_CLIMB
	var old := velocity
	velocity = velocity.lerp(wanted, 1.0 - exp(-delta * EASY_GRIP))
	# Motor speed only matters for the sound and the battery here.
	throttle_smooth = clampf(0.36 + (velocity - old).length() / delta * 0.012 + velocity.length() * 0.009, 0.0, 1.0)
	rotor = lerpf(rotor, throttle_smooth, 1.0 - exp(-delta / 0.06))


func _rotate_body(stick: Vector3, delta: float) -> void:
	var max_rate := deg_to_rad(max_rate_deg)
	var target := Vector3.ZERO
	if angle_mode:
		var euler := Basis(orientation).get_euler(EulerOrder.EULER_ORDER_YXZ)
		var tilt := deg_to_rad(angle_max_tilt_deg if strike == null else STRIKE_TILT_DEG)
		# Lean into turns so the drone carves instead of sliding wide.
		var drift := Basis(Vector3.UP, euler.y).inverse() * velocity
		var turn := atan(-drift.z * angular_velocity.y / (EARTH_GRAVITY * gravity_scale)) * 0.75
		turn = clampf(turn + drift.x * 0.06 * (1.0 - minf(absf(stick.z), 1.0)), -0.6, 0.6)
		var roll := clampf(-stick.z * tilt + turn, -tilt, tilt)
		if _is_aiming():
			tilt *= lerpf(0.35, 1.0, cos(_look.y))  # steep dives need less forward lean
		target.x = clampf((stick.x * tilt - euler.x) * angle_level_gain, -max_rate, max_rate)
		target.y = -_expo(stick.y) * deg_to_rad(angle_yaw_rate_deg)
		if _is_aiming() and armed:
			_look.x = wrapf(_look.x - control.look.x, -PI, PI)
			_look.y = clampf(_look.y + control.look.y, -1.3, 0.9)
			if absf(stick.y) > 0.01:
				_look.x = euler.y  # Q/E turn at a steady rate
			else:
				target.y = clampf(angle_difference(euler.y, _look.x) * 11.0, -4.6, 4.6)
		else:
			_look = Vector2(euler.y, 0.0)
		target.z = clampf((roll - euler.z) * angle_level_gain, -max_rate, max_rate)
	else:
		target = Vector3(_expo(stick.x), -_expo(stick.y) * 0.7, -_expo(stick.z)) * max_rate
		# Air pushes back on fast rotations at high speed.
		target /= 1.0 + velocity.length() * 0.004 * rotation_damping

	if not armed:
		target = Vector3.ZERO

	# Prop wash: falling back into your own dirty air shakes the quad.
	var sink := -(orientation.inverse() * velocity).y
	if armed and sink > 3.0 and rotor > 0.25:
		var shake := minf((sink - 3.0) / 9.0, 1.0) * rotor * air_density / SEA_LEVEL_DENSITY
		target += Vector3(
			sin(flight_time * 71.0) + sin(flight_time * 113.0),
			0.0,
			sin(flight_time * 83.0 + 1.0) + sin(flight_time * 127.0)
		) * shake * 0.9

	_rate_error = target - angular_velocity
	angular_velocity += _rate_error * (1.0 - exp(-delta / (0.028 * rotation_damping)))
	var angle := angular_velocity.length() * delta
	if angle > 0.000001:
		orientation = (orientation * Quaternion(angular_velocity.normalized(), angle)).normalized()
	quaternion = orientation


func _accelerate(stick: Vector3, delta: float) -> void:
	# Motors spin up quickly and slow down a bit later.
	var target_rotor := lerpf(IDLE_ROTOR, 1.0, throttle_smooth) if armed else 0.0
	var tau := 0.035 if target_rotor > rotor else 0.07 / rotor_brake
	rotor += (target_rotor - rotor) * (1.0 - exp(-delta / tau))

	var density := air_density / SEA_LEVEL_DENSITY
	var local := orientation.inverse() * velocity

	# Props lose bite as air already flows through them, and gain a little when sinking.
	var inflow := local.y / (PITCH_SPEED * maxf(rotor, 0.15))
	var bite := clampf(1.0 - prop_load * 0.9 * inflow, 0.1, 1.15)
	var power := motor_power * (1.0 if angle_mode else lerpf(1.0, BOOST_POWER, boost))
	var thrust := MAX_THRUST * power * rotor * rotor * density * bite
	var above_ground := position.y - (world.ground_height(position.x, position.z) if world != null else 0.0)
	thrust *= 1.0 + 0.12 * clampf(1.0 - above_ground, 0.0, 1.0)

	# Body drag grows with speed squared; spinning rotors add grip sideways.
	var force := Vector3(0.0, thrust, 0.0)
	force -= BODY_DRAG * drag_scale * density * local * velocity.length()
	force -= Vector3(local.x, 0.0, local.z) * 0.3 * air_grip * rotor * density
	var accel := orientation * force + Vector3.DOWN * EARTH_GRAVITY * gravity_scale

	if angle_mode and armed:
		# Beginner assist: brake when the sticks are let go.
		var push := minf(Vector2(stick.x, stick.z).length(), 1.0)
		accel -= Vector3(velocity.x, 0.0, velocity.z) * lerpf(1.1, 0.15, push)
		# Boost pushes where the sticks point.
		var heading := Basis(Vector3.UP, Basis(orientation).get_euler().y)
		accel += heading * Vector3(stick.z, 0.0, stick.x) * BOOST_PUSH * boost
	velocity += accel * delta


## Throttle at which a level drone neither climbs nor sinks.
func _hover_power() -> float:
	var full := MAX_THRUST * motor_power * maxf(air_density / SEA_LEVEL_DENSITY, 0.05)
	return clampf((sqrt(EARTH_GRAVITY * gravity_scale / full) - IDLE_ROTOR) / (1.0 - IDLE_ROTOR), 0.05, 0.95)


## Throttle that holds the current height, or climbs/descends on request.
func _altitude_hold_throttle(climb: float) -> float:
	var up_y := (orientation * Vector3.UP).y
	if up_y <= 0.0:
		return 0.0
	var rise := climb * angle_climb_speed
	if _is_aiming():
		# Forward flight follows the crosshair up and down.
		var ahead := -(Basis(Vector3.UP, _look.x).inverse() * velocity).z
		var push := maxf(-control.pitch, 0.0)
		rise += clampf(maxf(ahead, 0.0) * tan(_look.y), -20.0, 9.0) * minf(push * 2.0, 1.0)
		rise += push * 14.0 * sin(_look.y) * (1.0 - cos(_look.y))
	elif strike != null:
		# Kamikaze: once the camera looks down, sink along the line of sight, so
		# pushing forward flies into whatever is under the crosshair.
		var look := -camera.global_basis.z
		var flat := Vector2(look.x, look.z).length()
		if look.y < -0.02 and flat > 0.1:
			rise += maxf(Vector2(velocity.x, velocity.z).dot(Vector2(look.x, look.z) / flat), 0.0) * look.y / flat
	var wanted := EARTH_GRAVITY * gravity_scale + (rise - velocity.y) * 4.0
	var full := MAX_THRUST * motor_power * maxf(air_density / SEA_LEVEL_DENSITY, 0.05) * maxf(up_y, 0.4)
	return clampf((sqrt(maxf(wanted, 0.0) / full) - IDLE_ROTOR) / (1.0 - IDLE_ROTOR), 0.0, 1.0)


func _move(delta: float) -> void:
	var motion := velocity * delta
	var space := get_world_3d().direct_space_state
	_query.transform = Transform3D(Basis.IDENTITY, position)
	_query.motion = motion
	var hit := space.cast_motion(_query)
	if hit.size() == 2 and hit[1] < 1.0:
		position += motion * hit[1]
		_query.transform.origin = position
		_query.motion = Vector3.ZERO
		var info := space.get_rest_info(_query)
		var normal: Vector3 = info["normal"] if info.has("normal") else -velocity.normalized()
		if normal.dot(velocity) > 0.0 and info.has("point"):
			normal = (position - info["point"]).normalized()
		position += normal * 0.03
		_bump(normal, "You hit something too fast")
	else:
		position += motion
	if crashed_state or world == null:
		return

	for g in gates:
		_check_ring(g)
	if crashed_state:
		return

	var floor_y := world.ground_height(position.x, position.z)
	if world.water_level - floor_y > 0.35 and position.y < world.water_level + 0.08:
		position.y = world.water_level + 0.1
		_crash("You landed in the water")
		return
	if position.y < floor_y + 0.3:
		position.y = floor_y + 0.3
		_bump(Vector3.UP, "You hit the ground too fast")
		velocity.x *= 0.9
		velocity.z *= 0.9

	var distance := Vector2(position.x, position.z).distance_to(world.center)
	if distance > world.flight_radius:
		_crash("Signal lost: you flew too far away")
	elif distance > world.flight_radius * 0.85 and not _warned:
		_warned = true
		range_warning.emit()
	elif distance < world.flight_radius * 0.8:
		_warned = false


func _check_ring(g: Dictionary) -> void:
	var rel: Vector3 = position - g["position"]
	var fwd: Vector3 = g["forward"]
	var in_plane := rel - fwd * rel.dot(fwd)
	if in_plane.length_squared() < 0.0001:
		return
	var nearest: Vector3 = g["position"] + in_plane.normalized() * float(g["ring_radius"])
	var away := position - nearest
	var overlap := float(g["tube_radius"]) + body_radius - away.length()
	if overlap > 0.0 and away.length_squared() > 0.000001:
		position += away.normalized() * overlap
		_bump(away.normalized(), "You hit the gate too fast")


## Hard hits crash, soft ones bounce and knock the quad around a little.
func _bump(normal: Vector3, reason: String) -> void:
	var speed_in := -velocity.dot(normal)
	if speed_in > (EASY_CRASH if easy and strike == null else crash_speed):
		_crash(reason)
	elif speed_in > 0.0:
		if speed_in > 1.5:
			bumped.emit(speed_in / crash_speed)
		velocity += normal * speed_in * (1.35 if speed_in > 0.6 else 1.0)


## Sets the drone off on purpose (kamikaze mode).
func trigger(reason: String) -> void:
	_crash(reason)


func _crash(reason: String) -> void:
	if crashed_state:
		return
	crashed_state = true
	armed = false
	throttle_smooth = 0.0
	rotor = 0.0
	impact_velocity = velocity
	velocity = Vector3.ZERO
	if strike == null:
		_crash_sound.play()
	crashed.emit(reason)


func _check_gates() -> void:
	if gate_index >= gates.size():
		return
	var g: Dictionary = gates[gate_index]
	var center: Vector3 = g["position"]
	var forward: Vector3 = g["forward"]
	var d0 := (_prev_pos - center).dot(forward)
	var d1 := (position - center).dot(forward)
	if d0 < 0.0 and d1 >= 0.0:
		var span := maxf(absf(d1 - d0), 0.0001)
		var hit := _prev_pos.lerp(position, absf(d0) / span)
		if hit.distance_to(center) <= float(g["radius"]):
			gate_index += 1
			gate_passed.emit(gate_index, gates.size())
			if gate_index >= gates.size():
				best_time = lap_time if best_time <= 0.0 else minf(best_time, lap_time)
				lap_completed.emit(lap_time, best_time)
				gate_index = 0
				lap_time = 0.0


func _expo(v: float) -> float:
	var a := absf(v)
	return signf(v) * a * (rate_expo * a * a + (1.0 - rate_expo))


func _make_player(path: String, looped: bool) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	var stream := load(path) as AudioStreamWAV
	if looped:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = int(round(stream.get_length() * stream.mix_rate))
	player.stream = stream
	player.volume_db = -80.0 if looped else -4.0
	add_child(player)
	return player


## Four motors, each repitched by what the flight controller asks of it, plus wash and wind.
func _update_audio() -> void:
	var on := armed and not paused and not crashed_state
	var mix := (_rate_error * 0.012).clampf(-0.12, 0.12)
	var detune := [1.0, 1.013, 0.989, 1.006]
	for i in 4:
		var side := -1.0 if i % 2 == 0 else 1.0  # left, right
		var front := 1.0 if i < 2 else -1.0
		var spin := side * front
		var speed := clampf(rotor + mix.x * front + mix.z * side + mix.y * spin * 0.5, 0.05, 1.1)
		_motors[i].pitch_scale = (0.22 + 1.2 * speed) * detune[i] * (1.0 + 0.12 * boost)
		_motors[i].volume_db = linear_to_db(0.035 + 0.20 * pow(speed, 1.3)) if on else -80.0
	_wash.pitch_scale = 0.7 + rotor * 0.7
	_wash.volume_db = linear_to_db(0.02 + 0.30 * rotor * rotor) if on else -80.0
	var air := 0.0 if paused or crashed_state else velocity.length() / 35.0
	_wind.pitch_scale = 0.7 + minf(air, 1.5) * 0.6
	_wind.volume_db = linear_to_db(clampf(0.6 * pow(air, 1.5), 0.0001, 0.9))
