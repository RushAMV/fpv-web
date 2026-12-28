class_name FlightInput
extends Node

## Normalizes keyboard, pointer-lock mouse, gamepad (Mode 2), and virtual touch
## sticks into one set of drone controls: throttle (0..1) and pitch/yaw/roll (-1..1).
## Positive pitch = nose up, positive roll = bank right, positive yaw = turn right.

const DEADZONE := 0.08
const MOUSE_SENSITIVITY := 0.0024

var throttle: float = 0.0
var yaw: float = 0.0
var pitch: float = 0.0
var roll: float = 0.0

var mouse_yaw: float = 0.0
var mouse_pitch: float = 0.0

var touch_left: Vector2 = Vector2.ZERO
var touch_right: Vector2 = Vector2.ZERO

var _dragging: bool = false

var keyboard_enabled: bool = true
var gamepad_enabled: bool = true
var mouse_look_enabled: bool = true


func _unhandled_input(event: InputEvent) -> void:
	if not mouse_look_enabled:
		return
	# shortcut: pointer lock is blocked in iframes and some embedded browsers;
	# falling back to drag-to-look keeps mouse aim working, upgrade to
	# a lock-detecting JS bridge if edge-of-window aim ever matters.
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_dragging = (event as InputEventMouseButton).pressed
		return
	if event is InputEventMouseMotion and (Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED or _dragging):
		var mm := event as InputEventMouseMotion
		mouse_yaw += mm.relative.x * MOUSE_SENSITIVITY
		mouse_pitch -= mm.relative.y * MOUSE_SENSITIVITY


func poll(delta: float) -> void:
	var kb_throttle := 0.0
	var kb_yaw := 0.0
	var kb_pitch := 0.0
	var kb_roll := 0.0
	if keyboard_enabled:
		kb_throttle = float(Input.is_key_pressed(KEY_SHIFT)) - float(Input.is_key_pressed(KEY_CTRL))
		kb_throttle = clampf(kb_throttle, 0.0, 1.0)
		kb_yaw = float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q))
		kb_pitch = float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W))
		kb_roll = float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A))

	var pad_throttle := 0.0
	var pad_yaw := 0.0
	var pad_pitch := 0.0
	var pad_roll := 0.0
	if gamepad_enabled and not Input.get_connected_joypads().is_empty():
		var lx := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
		var ly := Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
		var rx := Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)
		var ry := Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
		pad_yaw = _dz(lx)
		pad_roll = _dz(rx)
		pad_pitch = _dz(ry)
		# Mode 2: left stick up = more throttle. Center stick = 0 throttle.
		pad_throttle = 0.0
		if ly < -DEADZONE:
			pad_throttle = clampf((-ly - DEADZONE) / (1.0 - DEADZONE), 0.0, 1.0)
		var r2 := Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT)
		var l2 := Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
		if r2 > DEADZONE:
			pad_throttle = clampf(pad_throttle + r2 * 0.6, 0.0, 1.0)
		if l2 > DEADZONE:
			pad_throttle = clampf(pad_throttle - l2 * 0.8, 0.0, 1.0)

	var touch_throttle := clampf(-touch_left.y, 0.0, 1.0)
	var touch_yaw := _dz(touch_left.x)
	var touch_roll := _dz(touch_right.x)
	var touch_pitch := _dz(touch_right.y)

	# Mouse look acts as a decaying rate command so it feels like a rate stick.
	var mouse_yaw_rate := clampf(mouse_yaw * 10.0, -1.0, 1.0)
	var mouse_pitch_rate := clampf(mouse_pitch * 10.0, -1.0, 1.0)
	var decay := exp(-delta * 12.0)
	mouse_yaw *= decay
	mouse_pitch *= decay

	yaw = _pick(kb_yaw, pad_yaw, touch_yaw, mouse_yaw_rate)
	pitch = _pick(kb_pitch, pad_pitch, touch_pitch, mouse_pitch_rate)
	roll = _pick(kb_roll, pad_roll, touch_roll, 0.0)
	throttle = maxf(kb_throttle, maxf(pad_throttle, touch_throttle))


func _dz(v: float) -> float:
	if absf(v) < DEADZONE:
		return 0.0
	return clampf((v - signf(v) * DEADZONE) / (1.0 - DEADZONE), -1.0, 1.0)


func _pick(a: float, b: float, c: float, d: float) -> float:
	var best := 0.0
	if absf(a) > absf(best):
		best = a
	if absf(b) > absf(best):
		best = b
	if absf(c) > absf(best):
		best = c
	if absf(d) > absf(best):
		best = d
	return best
