class_name FpvLessons
extends Node

## Flying school: ten short lessons in ANGLE mode. Each one is finished by doing it.
## The drone stays where it is between lessons; a crash only repeats the current one.

signal step_done(index: int)
signal finished()

const PAD := Vector3(0.0, 0.0, 18.0)
const CIRCLE := Vector3(0.0, 0.0, -14.0)
const HIGH_LOW := [Vector3(0.0, 9.0, -40.0), Vector3(0.0, 4.2, -66.0)]
const CURVE := [Vector3(20.0, 5.0, -88.0), Vector3(44.0, 5.0, -84.0), Vector3(56.0, 5.0, -60.0), Vector3(46.0, 5.0, -36.0)]

## Start is where a crash or restart puts the drone: position, and the point it faces.
const STEPS := [
	{"id": "climb", "title": "CLIMB", "start": Vector3(0.0, 0.4, 18.0), "face": CIRCLE},
	{"id": "hover", "title": "HOVER", "start": Vector3(0.0, 7.0, 18.0), "face": CIRCLE},
	{"id": "sink", "title": "SINK", "start": Vector3(0.0, 8.0, 18.0), "face": CIRCLE},
	{"id": "turn", "title": "TURN", "start": Vector3(0.0, 3.0, 18.0), "face": CIRCLE},
	{"id": "forward", "title": "STOP HERE", "start": Vector3(0.0, 3.0, 18.0), "face": CIRCLE},
	{"id": "side", "title": "SLIDE", "start": Vector3(0.0, 3.0, -14.0), "face": Vector3(0.0, 0.0, -40.0)},
	{"id": "height", "title": "AIM", "start": Vector3(0.0, 3.0, -14.0), "face": Vector3(0.0, 0.0, -40.0)},
	{"id": "curve", "title": "STEER", "start": Vector3(0.0, 5.0, -70.0), "face": Vector3(20.0, 0.0, -88.0)},
	{"id": "boost", "title": "BOOST", "start": Vector3(46.0, 5.0, -36.0), "face": PAD},
	{"id": "land", "title": "LAND", "start": Vector3(14.0, 6.0, -4.0), "face": PAD},
]

var drone: FpvDrone
var control: FlightInput
var world: FpvSchool
var touch: bool = false
var active: bool = false
var is_finished: bool = false
var index: int = 0
var attempt: int = 0  # goes up whenever a lesson starts or restarts

var _goals: Array[Vector3] = []  # places to reach or face, in order
var _held: float = 0.0
var _progress: float = 0.0
var _advance: bool = false
var _ding: AudioStreamPlayer


func _ready() -> void:
	_ding = AudioStreamPlayer.new()
	_ding.stream = load("res://assets/ding.wav")
	_ding.volume_db = -8.0
	add_child(_ding)


func begin(p_world: FpvSchool) -> void:
	world = p_world
	active = true
	is_finished = false
	index = 0
	_set_up()


func stop() -> void:
	active = false
	is_finished = false
	world = null


## Puts the drone back at the start of the current lesson.
func restart_step() -> void:
	if is_finished:
		is_finished = false
		index = 0
	_set_up()
	var step: Dictionary = STEPS[index]
	var to: Vector3 = step["face"] - step["start"]
	drone.place(step["start"], atan2(-to.x, -to.z))


func skip() -> void:
	if active and not is_finished:
		_advance = true


## Where the on-screen marker points, or null.
func marker() -> Variant:
	if not active or is_finished:
		return null
	if not drone.gates.is_empty():
		return drone.gates[drone.gate_index % drone.gates.size()]["position"]
	if _goals.is_empty():
		return null
	return _goals[0] if id() == "turn" else _goals[0] + Vector3.UP * 1.5


func title() -> String:
	return STEPS[index]["title"]


func progress() -> float:
	return _progress


func id() -> String:
	return STEPS[index]["id"]


## Show sticks instead of keys and mouse.
func uses_sticks() -> bool:
	return control.pad_used or touch


func on_touch() -> bool:
	return touch and not control.pad_used


func skip_key() -> String:
	if control.pad_used:
		return "D-PAD RIGHT"
	return "" if touch else "N"


## SLIDE goes left first, then back.
func goes_left() -> bool:
	return _goals.size() == 2


func _set_up() -> void:
	attempt += 1
	_held = 0.0
	_progress = 0.0
	_advance = false
	_goals.clear()
	world.clear_props()
	match id():
		"turn":
			_goals = [Vector3(-26.0, 4.0, 18.0), Vector3(26.0, 4.0, 18.0), Vector3(0.0, 4.0, -8.0)]
			for at in _goals:
				world.put_beacon(at)
			world.set_active_gate(0)
		"forward":
			_goals = [CIRCLE]
		"side":
			_goals = [CIRCLE + Vector3.LEFT * 16.0, CIRCLE]
		"height":
			world.put_gates(HIGH_LOW, CIRCLE)
		"curve":
			world.put_gates(CURVE, HIGH_LOW[1])
		"land":
			_goals = [PAD]
	if id() in ["forward", "side", "land"]:
		world.put_circle(_goals[0])
	drone.gates = world.gates
	drone.gate_index = 0


func _physics_process(delta: float) -> void:
	if not active or is_finished or drone.paused or drone.crashed_state or not drone.armed:
		return
	var speed := drone.velocity.length()
	match id():
		"climb":
			_progress = clampf(drone.position.y / 7.0, 0.0, 1.0)
			_advance = _advance or _progress >= 1.0
		"hover":
			_hold(speed < 1.0 and is_zero_approx(control.climb), 3.0, delta)
		"sink":
			_progress = clampf((8.0 - drone.position.y) / 5.0, 0.0, 1.0)
			_advance = _advance or _progress >= 1.0
		"turn":
			var to := _goals[0] - drone.position
			var facing := Basis(drone.orientation).get_euler().y
			_hold(absf(angle_difference(facing, atan2(-to.x, -to.z))) < 0.12, 0.7, delta)
		"forward", "side":
			_hold(_over_goal() and speed < 2.0, 1.0, delta)
		"height", "curve":
			_progress = float(drone.gate_index) / maxi(drone.gates.size(), 1)
		"boost":
			_held += delta if drone.boost > 0.5 and speed > 9.0 else 0.0
			_progress = clampf(_held / 2.0, 0.0, 1.0)
			_advance = _advance or _progress >= 1.0
		"land":
			_hold(_over_goal() and drone.position.y < 0.6 and speed < 1.5, 0.8, delta)
	if _advance:
		_next()


## Fills the bar while a condition holds, and moves on to the next goal when it is full.
func _hold(ok: bool, seconds: float, delta: float) -> void:
	_held = _held + delta if ok else maxf(0.0, _held - delta * 2.0)
	_progress = clampf(_held / seconds, 0.0, 1.0)
	if _progress < 1.0:
		return
	if _goals.size() <= 1:
		_advance = true
		return
	_goals.pop_front()
	_held = 0.0
	_ding.pitch_scale = 0.8
	_ding.play()
	if id() == "turn":
		world.set_active_gate(3 - _goals.size())
	else:
		world.put_circle(_goals[0])


func _over_goal() -> bool:
	return Vector2(drone.position.x - _goals[0].x, drone.position.z - _goals[0].z).length() < FpvSchool.CIRCLE_RADIUS


## The drone calls every finished set of gates a lap.
func gates_done() -> void:
	_advance = true


func _next() -> void:
	_ding.pitch_scale = 1.0
	_ding.play()
	var done := index
	if index + 1 >= STEPS.size():
		_advance = false
		_progress = 1.0
		is_finished = true
		finished.emit()
		return
	index += 1
	_set_up()
	step_done.emit(done)
