extends Node3D

## Wires the procedural world, drone flight model, input normalizer, and HUD.
## Desktop uses Pointer Lock (requested inside a real input event, as browsers
## require); mobile/touch uses on-screen virtual sticks.

@export var default_mobile_quality: bool = false

var world: FpvWorld
var drone: FpvDrone
var control: FlightInput
var hud: FpvHud
var motor_player: AudioStreamPlayer

var _flying: bool = false
var _touch_mode: bool = false


func _ready() -> void:
	_touch_mode = DisplayServer.is_touchscreen_available()

	control = FlightInput.new()
	control.name = "FlightInput"
	add_child(control)

	world = FpvWorld.new()
	world.name = "World"
	add_child(world)

	drone = FpvDrone.new()
	drone.name = "Drone"
	drone.setup(control, world.gates)
	add_child(drone)

	var camera := Camera3D.new()
	camera.name = "Camera3D"
	drone.add_child(camera)

	motor_player = AudioStreamPlayer.new()
	motor_player.name = "MotorAudio"
	var motor_wav := load("res://assets/motor_loop.wav") as AudioStreamWAV
	if motor_wav != null:
		motor_wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		motor_player.stream = motor_wav
	drone.add_child(motor_player)
	drone.motor_player = motor_player

	hud = FpvHud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.set_drone(drone)
	hud.set_touch_mode(_touch_mode)
	var start_quality := 1 if (default_mobile_quality or (_touch_mode and OS.has_feature("web"))) else 0
	hud.set_quality(start_quality)
	_apply_quality(start_quality)
	hud.show_start(true)

	control.touch_left = Vector2.ZERO
	control.touch_right = Vector2.ZERO
	hud.stick_left_changed.connect(func(v: Vector2): control.touch_left = v)
	hud.stick_right_changed.connect(func(v: Vector2): control.touch_right = v)
	hud.flight_started.connect(_start_flight)
	hud.flight_paused.connect(_resume_flight)
	hud.reset_requested.connect(_reset_drone)
	hud.mode_toggled.connect(_toggle_mode)
	hud.quality_changed.connect(_apply_quality)

	drone.crashed.connect(func():
		_flying = false
		drone.disarm()
		if not _touch_mode:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		hud.show_notice("CRASHED - click to restart", 3.0)
		hud.show_pause(true)
	)
	drone.gate_passed.connect(func(index: int, total: int):
		hud.show_notice("GATE %d / %d" % [index, total], 1.0)
	)
	drone.lap_completed.connect(func(lap: float, best: float):
		hud.show_notice("LAP %s  (BEST %s)" % [hud.format_time(lap), hud.format_time(best)], 3.0)
		drone.reset()
		drone.arm()
	)
	drone.battery_depleted.connect(func():
		hud.show_notice("BATTERY EMPTY - click to restart", 3.0)
	)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		match key_event.keycode:
			KEY_F:
				_toggle_mode()
			KEY_R:
				_reset_drone()
			KEY_H:
				hud.set_quality(1 - hud.quality)
				_apply_quality(hud.quality)
			KEY_ESCAPE:
				if _flying:
					_pause_flight()



func _unhandled_input(event: InputEvent) -> void:
	# Browsers only grant Pointer Lock / AudioContext from a genuine input event.
	# _unhandled_input runs synchronously within that event, and ignores clicks
	# consumed by menu buttons (so quality/reset buttons don't start the flight).
	if hud.is_menu_open() and _is_activation(event):
		_start_flight()


func _is_activation(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return (event as InputEventMouseButton).pressed
	if event is InputEventScreenTouch:
		return (event as InputEventScreenTouch).pressed
	if event is InputEventKey:
		var k := event as InputEventKey
		return k.pressed and (k.keycode == KEY_ENTER or k.keycode == KEY_SPACE)
	return false


func _start_flight() -> void:
	if _flying:
		return
	if drone.crashed_state or drone.battery <= 0.0:
		_reset_drone()
	hud.show_start(false)
	hud.show_pause(false)
	_flying = true
	drone.arm()
	if _touch_mode:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		control.mouse_look_enabled = false
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		control.mouse_look_enabled = true


func _pause_flight() -> void:
	if not _flying:
		return
	_flying = false
	drone.disarm()
	hud.show_pause(true)


func _resume_flight() -> void:
	_flying = false
	_start_flight()


func _reset_drone() -> void:
	drone.reset()
	_flying = false
	drone.disarm()
	hud.show_pause(false)
	hud.show_start(true)
	hud.show_notice("DRONE RESET", 1.5)


func _toggle_mode() -> void:
	drone.angle_mode = not drone.angle_mode
	hud.show_notice("MODE: " + ("ANGLE" if drone.angle_mode else "ACRO"), 1.2)


func _apply_quality(q: int) -> void:
	world.set_low_quality(q == 1)
	if drone.camera != null:
		drone.camera.fov = drone.camera_fov if q == 0 else 95.0
