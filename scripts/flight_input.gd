class_name FlightInput
extends Node

## Normalizes keyboard, pointer-lock mouse, gamepad (Mode 2), and virtual touch
## sticks into one set of drone controls: throttle (0..1) and pitch/yaw/roll (-1..1).
## ACRO is flown like a real drone (Mode 2): the left stick is throttle over its whole
## travel and yaw, the right stick is pitch and roll. On a keyboard WASD is the left stick
## and the mouse or the arrow keys are the right one.
## Positive pitch = nose up, positive roll = bank right, positive yaw = turn right.

signal pad_connected(pad_name: String)
signal pad_lost(was_flying: bool)

const DEADZONE := 0.10
const TOUCH_DEADZONE := 0.06  # smaller than stick/gamepad; fingers are imprecise
const RADIO_DEADZONE := 0.02
const KEY_RAMP := 6.0  # how fast a held key reaches full stick
const ACRO_KEY_LIMIT := 0.45  # keys are on/off, so cap them in ACRO
const KEY_THROTTLE_RATE := 0.6  # ACRO throttle change per second
const MOUSE_SENSITIVITY := 0.0024
const LOOK_SENSITIVITY := 0.0022  # EASY, radians per pixel
const TOUCH_LOOK := 0.0036  # EASY on a phone, radians per swiped pixel
const TOUCH_ACRO := Vector3(0.6, 0.7, 0.6)  # pitch, yaw, roll: a thumb is no precise stick
const LOOK_RATE := Vector2(2.7, 1.9)  # EASY, radians per second at full stick

var throttle: float = 0.0  # ACRO: direct motor power
var hover: float = 0.42  # ACRO: motor power that carries the drone, set by it
var left_stick: Vector2 = Vector2.ZERO  # ACRO: where the sticks are (right, up)
var right_stick: Vector2 = Vector2.ZERO
var climb: float = 0.0  # ANGLE: -1 descend, 0 hold height, 1 climb
var yaw: float = 0.0
var pitch: float = 0.0
var roll: float = 0.0

var mouse_yaw: float = 0.0
var mouse_pitch: float = 0.0

var look: Vector2 = Vector2.ZERO  # EASY, ANGLE: view turn this tick, radians (right, up)
var _mouse_look: Vector2 = Vector2.ZERO

var touch_left: Vector2 = Vector2.ZERO
var touch_right: Vector2 = Vector2.ZERO
var touch_look: Vector2 = Vector2.ZERO  # EASY: pixels swiped since the last tick
var touch_climb: float = 0.0  # EASY: up and down buttons
var touch_boost: bool = false
var touch_used: bool = false  # playing on a touchscreen

var pad: int = -1  # controller in use, -1 = none
var pad_used: bool = false  # true while the controller is the last thing touched

var _dragging: bool = false
var boost: bool = false  # Shift or the right bumper

var _key_throttle: float = 0.0
var _key_stick: Vector3 = Vector3.ZERO  # pitch, yaw, roll

var keyboard_enabled: bool = true
var gamepad_enabled: bool = true
var mouse_look_enabled: bool = true


func _ready() -> void:
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	var found := Input.get_connected_joypads()
	if not found.is_empty():
		pad = found[0]


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		if pad < 0:
			pad = device
		pad_connected.emit(Input.get_joy_name(device))
	elif device == pad:
		var left := Input.get_connected_joypads()
		pad = left[0] if not left.is_empty() else -1
		var in_use := pad_used
		pad_used = false
		pad_lost.emit(in_use)


## The controller that moved last is the one that flies.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.3):
		pad = event.device
		pad_used = true
	elif event is InputEventKey or event is InputEventScreenTouch:
		pad_used = false


## Mouse and keyboard pilots aim the camera; sticks fly with it fixed to the frame.
func is_mouse_pilot() -> bool:
	return mouse_look_enabled and not pad_used


## Gamepads have a known button layout; RC radios show up as an unknown joystick.
func is_radio() -> bool:
	return pad >= 0 and not Input.is_joy_known(pad)


func rumble(weak: float, strong: float, seconds: float) -> void:
	if pad >= 0 and pad_used:
		Input.start_joy_vibration(pad, weak, strong, seconds)
	elif touch_used and maxf(weak, strong) > 0.3:
		Input.vibrate_handheld(int(seconds * 400.0))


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
		_mouse_look += Vector2(mm.relative.x, -mm.relative.y) * LOOK_SENSITIVITY
		mouse_yaw += mm.relative.x * MOUSE_SENSITIVITY
		mouse_pitch -= mm.relative.y * MOUSE_SENSITIVITY


func reset_throttle() -> void:
	_key_throttle = 0.0
	_key_stick = Vector3.ZERO
	mouse_yaw = 0.0
	mouse_pitch = 0.0
	_mouse_look = Vector2.ZERO
	touch_look = Vector2.ZERO


func set_key_throttle(power: float) -> void:
	_key_throttle = power / hover * 0.5 if power < hover else 0.5 + (power - hover) / (1.0 - hover) * 0.5


## Stick position 0..1 to motor power. The middle just carries the drone, so a gamepad
## stick that springs back does not drop it.
func _power(stick: float) -> float:
	return lerpf(0.0, hover, stick * 2.0) if stick < 0.5 else lerpf(hover, 1.0, stick * 2.0 - 1.0)


func poll(delta: float, angle_mode: bool, easy := false) -> void:
	if easy or angle_mode:
		mouse_yaw = 0.0  # the mouse turns the view directly instead
		mouse_pitch = 0.0
	var acro := not angle_mode and not easy
	var look_stick := Vector2.ZERO
	var kb_climb := 0.0
	var kb_yaw := 0.0
	var kb_pitch := 0.0
	var kb_roll := 0.0
	if keyboard_enabled:
		# Not Ctrl: Ctrl+W closes the browser tab.
		kb_climb = float(Input.is_key_pressed(KEY_SPACE)) - float(Input.is_key_pressed(KEY_C))
		kb_yaw = float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q))
		kb_pitch = float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W))
		kb_roll = float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A))
		if acro:
			kb_climb = clampf(kb_climb - kb_pitch, -1.0, 1.0)
			kb_yaw = clampf(kb_yaw + kb_roll, -1.0, 1.0)
			kb_pitch = float(Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_UP))
			kb_roll = float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT))

	var key_limit := 1.0 if angle_mode else ACRO_KEY_LIMIT
	_key_stick = _key_stick.move_toward(Vector3(kb_pitch, kb_yaw, kb_roll) * key_limit, delta * KEY_RAMP)
	# In ACRO the keyboard throttle stays where you leave it, like a real throttle stick.
	_key_throttle = 0.0 if angle_mode else clampf(_key_throttle + kb_climb * KEY_THROTTLE_RATE * delta, 0.0, 1.0)

	boost = touch_boost or (keyboard_enabled and Input.is_key_pressed(KEY_SHIFT))
	if pad >= 0 and not is_radio():
		boost = boost or Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER)

	var pad_climb := 0.0
	var pad_throttle := 0.0  # stick position, 0 = all the way down
	var pad_yaw := 0.0
	var pad_pitch := 0.0
	var pad_roll := 0.0
	if gamepad_enabled and pad >= 0:
		if is_radio():
			# RC radio over USB: channels arrive as roll, pitch, throttle, yaw (AETR) with
			# up = positive, and the throttle stick uses its whole travel.
			pad_roll = _dz(Input.get_joy_axis(pad, 0 as JoyAxis), RADIO_DEADZONE)
			pad_pitch = -_dz(Input.get_joy_axis(pad, 1 as JoyAxis), RADIO_DEADZONE)
			pad_yaw = _dz(Input.get_joy_axis(pad, 3 as JoyAxis), RADIO_DEADZONE)
			var stick := Input.get_joy_axis(pad, 2 as JoyAxis)
			pad_climb = _dz(stick)
			pad_throttle = clampf(stick * 0.5 + 0.5, 0.0, 1.0) if pad_used else 0.0
		elif easy:
			# Like any other game: left stick moves, right stick looks, triggers go up and down.
			pad_roll = _dz(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X))
			pad_pitch = _dz(Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y))
			look_stick = Vector2(_dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X)), -_dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y)))
			pad_climb = _dz(Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT)) - _dz(Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT))
		else:
			pad_yaw = _dz(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X))
			pad_roll = _dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X))
			pad_pitch = _dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
			# Mode 2: left stick up (or the right trigger) = more throttle, down = less.
			var up := -_dz(Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y))
			var triggers := _dz(Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT)) - _dz(Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT))
			pad_climb = clampf(up + triggers, -1.0, 1.0)
			pad_throttle = pad_climb * 0.5 + 0.5

	var touch_throttle := -_dz(touch_left.y, TOUCH_DEADZONE) * 0.5 + 0.5
	var left := _thumb(touch_left)
	var right := _thumb(touch_right)
	var touch_yaw := left.x
	var touch_roll := right.x
	var touch_pitch := right.y
	var touch_up := -left.y
	if easy:
		# Like other phone games: the left thumb moves, the right one swipes to look.
		touch_yaw = 0.0
		touch_roll = left.x
		touch_pitch = left.y
		touch_up = touch_climb
	elif acro:
		touch_pitch *= TOUCH_ACRO.x
		touch_yaw *= TOUCH_ACRO.y
		touch_roll *= TOUCH_ACRO.z

	# Mouse look acts as a decaying rate command so it feels like a rate stick.
	var mouse_yaw_rate := clampf(mouse_yaw * 10.0, -1.0, 1.0)
	var mouse_pitch_rate := clampf(mouse_pitch * 10.0, -1.0, 1.0)
	var decay := exp(-delta * 12.0)
	mouse_yaw *= decay
	mouse_pitch *= decay

	# In ACRO the mouse is the right stick: push it forward to tip forward.
	yaw = _pick(_key_stick.y, pad_yaw, touch_yaw, 0.0 if acro else mouse_yaw_rate)
	pitch = _pick(_key_stick.x, pad_pitch, touch_pitch, -mouse_pitch_rate if acro else mouse_pitch_rate)
	roll = _pick(_key_stick.z, pad_roll, touch_roll, mouse_yaw_rate if acro else 0.0)
	var stick_up := _key_throttle
	if pad_used:
		stick_up = pad_throttle
	elif touch_used:
		stick_up = touch_throttle
	# A radio has its own throttle curve.
	throttle = stick_up if pad_used and is_radio() else _power(stick_up)
	left_stick = Vector2(yaw, stick_up * 2.0 - 1.0)
	right_stick = Vector2(roll, -pitch)
	climb = _pick(kb_climb, pad_climb, touch_up, 0.0)
	if easy:
		look_stick.x = clampf(look_stick.x + yaw, -1.0, 1.0)
		look_stick *= look_stick.abs().lerp(Vector2.ONE, 0.4)  # gentle around the centre
		look = _mouse_look + look_stick * LOOK_RATE * delta + Vector2(touch_look.x, -touch_look.y) * TOUCH_LOOK
	else:
		look = _mouse_look if angle_mode else Vector2.ZERO
	_mouse_look = Vector2.ZERO
	touch_look = Vector2.ZERO


## A thumb never moves perfectly straight, so the weaker direction counts for less, and
## the middle of the stick is gentle.
func _thumb(at: Vector2) -> Vector2:
	var big := maxf(absf(at.x), absf(at.y))
	if big < TOUCH_DEADZONE:
		return Vector2.ZERO
	var out := Vector2.ZERO
	for i in 2:
		var v := _dz(at[i], TOUCH_DEADZONE) * smoothstep(0.1, 0.45, absf(at[i]) / big)
		out[i] = v * lerpf(absf(v), 1.0, 0.45)
	return out


func _dz(v: float, zone := DEADZONE) -> float:
	if absf(v) < zone:
		return 0.0
	return clampf((v - signf(v) * zone) / (1.0 - zone), -1.0, 1.0)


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
