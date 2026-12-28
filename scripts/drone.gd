class_name FpvDrone
extends Node3D

## Custom kinematic quadcopter flight model. Fixed-timestep friendly, no rigid-body
## solver jitter, tuned for responsive Acro (rate) and self-leveling Angle modes.

signal crashed()
signal gate_passed(index: int, total: int)
signal lap_completed(lap_time: float, best_time: float)
signal battery_depleted()

@export var gravity: float = 9.81
@export var max_thrust: float = 24.0
@export var linear_drag: float = 0.28
@export var quadratic_drag: float = 0.035
@export var max_speed: float = 45.0
@export var hover_throttle: float = 0.41
@export var rate_expo: float = 0.35
@export var acro_max_rate_deg: Vector3 = Vector3(620.0, 420.0, 650.0)
@export var angle_max_tilt_deg: float = 42.0
@export var angle_level_gain: float = 9.0
@export var camera_tilt_deg: float = 28.0
@export var camera_fov: float = 110.0
@export var battery_drain_idle: float = 0.25
@export var battery_drain_throttle: float = 1.15

var orientation: Quaternion = Quaternion.IDENTITY
var velocity: Vector3 = Vector3.ZERO
var throttle_smooth: float = 0.0
var armed: bool = false
var angle_mode: bool = false
var battery: float = 100.0
var crashed_state: bool = false
var flight_time: float = 0.0
var lap_time: float = 0.0
var best_time: float = 0.0
var gate_index: int = 0
var gates: Array[Dictionary] = []

var control: FlightInput
var motor_player: AudioStreamPlayer
var camera: Camera3D
var _prev_pos: Vector3 = Vector3.ZERO


func _ready() -> void:
	camera = get_node_or_null("Camera3D") as Camera3D
	if camera != null:
		camera.fov = camera_fov
		camera.rotation.x = deg_to_rad(-camera_tilt_deg)
	motor_player = get_node_or_null("MotorAudio") as AudioStreamPlayer
	reset()


func setup(p_control: FlightInput, p_gates: Array[Dictionary]) -> void:
	control = p_control
	gates = p_gates


func reset() -> void:
	position = Vector3(0.0, 1.2, 18.0)
	orientation = Quaternion.IDENTITY
	velocity = Vector3.ZERO
	_prev_pos = position
	throttle_smooth = 0.0
	battery = 100.0
	crashed_state = false
	flight_time = 0.0
	lap_time = 0.0
	gate_index = 0
	armed = false
	if motor_player != null:
		motor_player.play()


func arm() -> void:
	if not crashed_state and battery > 0.0:
		armed = true


func disarm() -> void:
	armed = false
	throttle_smooth = 0.0


func _physics_process(delta: float) -> void:
	if control != null:
		control.poll(delta)

	if crashed_state:
		velocity = Vector3.ZERO
		_update_audio()
		return

	var thr := 0.0
	var yaw_in := 0.0
	var pitch_in := 0.0
	var roll_in := 0.0
	if control != null and armed and battery > 0.0:
		thr = control.throttle
		yaw_in = control.yaw
		pitch_in = control.pitch
		roll_in = control.roll

	throttle_smooth = move_toward(throttle_smooth, thr, delta * 6.5)

	# Body-frame angular rates in rad/s: x = pitch up, y = yaw right, z = roll left
	var pitch_rate := 0.0
	var yaw_rate := 0.0
	var roll_rate := 0.0
	if angle_mode:
		var euler := Basis(orientation).get_euler(EulerOrder.EULER_ORDER_YXZ)
		var target_pitch := pitch_in * angle_max_tilt_deg
		var target_roll := -roll_in * angle_max_tilt_deg
		pitch_rate = deg_to_rad(clampf((target_pitch - rad_to_deg(euler.x)) * angle_level_gain, -acro_max_rate_deg.x, acro_max_rate_deg.x))
		roll_rate = deg_to_rad(clampf((target_roll - rad_to_deg(euler.z)) * angle_level_gain, -acro_max_rate_deg.z, acro_max_rate_deg.z))
		yaw_rate = -deg_to_rad(_expo(yaw_in) * acro_max_rate_deg.y)
	else:
		pitch_rate = deg_to_rad(_expo(pitch_in) * acro_max_rate_deg.x)
		yaw_rate = -deg_to_rad(_expo(yaw_in) * acro_max_rate_deg.y)
		roll_rate = -deg_to_rad(_expo(roll_in) * acro_max_rate_deg.z)

	orientation = (
		orientation
		* Quaternion(Vector3.RIGHT, pitch_rate * delta)
		* Quaternion(Vector3.UP, yaw_rate * delta)
		* Quaternion(Vector3.BACK, roll_rate * delta)
	).normalized()

	var thrust_accel := 0.0
	if armed and battery > 0.0:
		thrust_accel = throttle_smooth * max_thrust

	var accel := (orientation * Vector3.UP) * thrust_accel + Vector3.DOWN * gravity
	accel -= velocity * (linear_drag + quadratic_drag * velocity.length())
	velocity += accel * delta
	if velocity.length() > max_speed:
		velocity = velocity.normalized() * max_speed

	_prev_pos = position
	position += velocity * delta

	if position.y < 0.35:
		var impact := -velocity.y
		position.y = 0.35
		if impact > 7.0:
			crashed_state = true
			armed = false
			crashed.emit()
		else:
			velocity.y = maxf(velocity.y, 0.0)
			velocity.x *= 0.86
			velocity.z *= 0.86

	flight_time += delta
	if armed:
		lap_time += delta
		battery = maxf(0.0, battery - (battery_drain_idle + throttle_smooth * battery_drain_throttle) * delta)
		if battery <= 0.0:
			armed = false
			battery_depleted.emit()

	_check_gates()
	_update_audio()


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
		if hit.distance_to(center) <= float(g["radius"]) * 0.95:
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


func _update_audio() -> void:
	if motor_player == null:
		return
	motor_player.pitch_scale = 0.55 + throttle_smooth * 1.45
	var level := 0.10 + throttle_smooth * 0.65 if (armed and not crashed_state and battery > 0.0) else 0.001
	motor_player.volume_db = linear_to_db(level)
