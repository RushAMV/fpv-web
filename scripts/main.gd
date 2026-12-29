extends Node3D

## Wires the procedural world, drone flight model, input normalizer, and HUD.
## Desktop uses Pointer Lock (requested inside a real input event, as browsers
## require); mobile/touch uses on-screen virtual sticks.

@export var default_mobile_quality: bool = false

const MAPS := ["FACTORY", "FREE ROAM", "TRAINING"]

var world: FpvWorld
var drone: FpvDrone
var control: FlightInput
var hud: FpvHud
var lens: FpvLens
var map_index: int = 0
var strike: FpvStrike
var kamikaze: bool = false

var _flying: bool = false
var _touch_mode: bool = false
var _loading: bool = false
var _between_drones: bool = false
var _attempt: int = 0
var _had_pointer_lock: bool = false


func _ready() -> void:
	_touch_mode = DisplayServer.is_touchscreen_available()
	# Godot 4.8 has no controller button for "press" in its default UI actions.
	var press := InputEventJoypadButton.new()
	press.button_index = JOY_BUTTON_A
	press.device = -1
	InputMap.action_add_event("ui_accept", press)

	control = FlightInput.new()
	control.name = "FlightInput"
	add_child(control)

	world = _make_world()
	add_child(world)

	drone = FpvDrone.new()
	drone.name = "Drone"
	drone.setup(control, world)
	add_child(drone)

	strike = FpvStrike.new()
	strike.name = "Strike"
	strike.drone = drone
	add_child(strike)
	strike.mission_over.connect(_on_mission_over)
	strike.drone_hit.connect(func(damage: float):
		control.rumble(0.5, minf(damage / 40.0, 1.0), 0.15)
		hud.flash_static(0.12 + damage * 0.006)
	)

	lens = FpvLens.new()
	lens.name = "Lens"
	add_child(lens)
	lens.drone = drone

	hud = FpvHud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.set_drone(drone, lens)
	hud.set_map_name(MAPS[map_index])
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
	hud.map_toggled.connect(_next_map)
	hud.kamikaze_toggled.connect(_toggle_kamikaze)
	hud.set_mode_name(false)

	control.pad_connected.connect(func(pad_name: String): hud.show_notice("CONTROLLER: " + pad_name, 2.5))
	control.pad_lost.connect(func(in_use: bool):
		if not in_use:
			return
		if _flying:
			_pause_flight()
		hud.show_notice("CONTROLLER DISCONNECTED", 2.5)
	)
	drone.bumped.connect(func(strength: float): control.rumble(strength * 0.6, strength * 0.4, 0.12))
	drone.range_warning.connect(func(): hud.show_notice("WEAK SIGNAL - TURN BACK", 2.0))
	drone.crashed.connect(func(reason: String):
		if kamikaze:
			control.rumble(1.0, 1.0, 0.6)
			_on_detonated()
			return
		control.rumble(0.8, 1.0, 0.4)
		_end_flight("CRASHED", reason, "CLICK TO RESTART")
	)
	drone.gate_passed.connect(func(index: int, total: int):
		world.set_active_gate(index % total)
		control.rumble(0.35, 0.0, 0.1)
		hud.show_notice("GATE %d / %d" % [index, total], 1.0)
	)
	drone.lap_completed.connect(func(lap: float, best: float):
		hud.show_notice("LAP %s  (BEST %s)" % [hud.format_time(lap), hud.format_time(best)], 3.0)
		drone.reset()
		world.set_active_gate(0)
		drone.arm()
	)
	drone.battery_depleted.connect(func():
		if kamikaze:
			drone.trigger("Battery empty")
			return
		_end_flight("BATTERY EMPTY", "Finish the lap to get a fresh battery", "CLICK TO RESTART")
	)


func _process(_delta: float) -> void:
	# Browsers use ESC to release the pointer and may not send us the key, so
	# losing the lock mid-flight also pauses.
	var locked := Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	if _flying and _had_pointer_lock and not locked:
		_pause_flight()
	_had_pointer_lock = locked


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _flying:
		_pause_flight()


func _input(event: InputEvent) -> void:
	# On RC radios the buttons are switches in unknown places, so only gamepads use them.
	if event is InputEventJoypadButton and event.pressed and Input.is_joy_known(event.device):
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_START:
				if _flying:
					_pause_flight()
				else:
					_start_flight()
			JOY_BUTTON_Y:
				_toggle_mode()
			JOY_BUTTON_X:
				_detonate()
			JOY_BUTTON_BACK:
				_restart()
			JOY_BUTTON_B:
				if hud.is_menu_open():
					hud.close_physics_panel()
			JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN:
				if _flying:
					var change := 5.0 if event.button_index == JOY_BUTTON_DPAD_UP else -5.0
					hud.set_camera_tilt(drone.camera_tilt_deg + change)
					hud.show_notice("CAMERA TILT %d" % roundi(drone.camera_tilt_deg), 1.0)
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		match key_event.keycode:
			KEY_F:
				_toggle_mode()
			KEY_G:
				_detonate()
			KEY_R:
				_restart()
			KEY_H:
				hud.toggle_analog_fx()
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
	if _flying or _loading or _between_drones:
		return
	if drone.crashed_state and world.free_roam and not kamikaze:
		drone.respawn()
	elif drone.crashed_state or drone.battery <= 0.0:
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
	_end_flight("PAUSED", "The drone is frozen in place", "CLICK TO RESUME")
	drone.paused = true


func _end_flight(title: String, subtitle: String, button_text: String) -> void:
	_flying = false
	drone.disarm()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	hud.set_pause_text(title, subtitle, button_text)
	hud.show_pause(true)


func _resume_flight() -> void:
	_flying = false
	_start_flight()


func _reset_drone() -> void:
	drone.reset()
	_between_drones = false
	if kamikaze:
		strike.begin(world)
	world.set_active_gate(0)
	_flying = false
	drone.disarm()
	hud.show_pause(false)
	hud.show_start(true)
	hud.show_notice("DRONE RESET", 1.5)


func _restart() -> void:
	var resume := _flying or _between_drones or drone.crashed_state or drone.battery <= 0.0
	_reset_drone()
	if resume:
		_start_flight()


func _toggle_mode() -> void:
	# ANGLE -> ACRO -> EASY -> ANGLE
	if drone.easy:
		drone.easy = false
	elif drone.angle_mode:
		drone.angle_mode = false
	else:
		drone.angle_mode = true
		drone.easy = true
	# Keep the current power when switching mid-air so the drone does not drop.
	if _flying and not _touch_mode and not control.pad_used:
		control.set_key_throttle(drone.throttle_smooth)
	hud.show_notice("CONTROLS: " + drone.mode_name(), 1.2)


func _apply_quality(q: int) -> void:
	world.set_low_quality(q == 1)
	lens.set_low_quality(q == 1)
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if q == 1 else Viewport.MSAA_4X
	get_viewport().scaling_3d_scale = 0.75 if q == 1 else 1.0


func _make_world() -> FpvWorld:
	match MAPS[map_index]:
		"FACTORY":
			return FpvFactory.new()
		"FREE ROAM":
			return FpvValley.new()
	return FpvWorld.new()


func _next_map() -> void:
	if _loading:
		return
	_loading = true
	map_index = (map_index + 1) % MAPS.size()
	_flying = false
	strike.stop()
	drone.disarm()
	drone.paused = true
	hud.set_map_name("LOADING...")
	await get_tree().process_frame
	await get_tree().process_frame
	world.free()
	world = _make_world()
	add_child(world)
	world.show_gates(not kamikaze)
	drone.setup(control, world)
	_apply_quality(hud.quality)
	_loading = false
	_reset_drone()
	hud.set_map_name(MAPS[map_index])
	hud.focus_map_button()


# --- Kamikaze mode ------------------------------------------------------------

func _toggle_kamikaze() -> void:
	if _loading:
		return
	kamikaze = not kamikaze
	drone.strike = strike if kamikaze else null
	drone.crash_speed = FpvStrike.HIT_SPEED if kamikaze else FpvDrone.CRASH_SPEED
	drone.setup(control, world)
	world.show_gates(not kamikaze)
	if not kamikaze:
		strike.stop()
	_reset_drone()
	hud.set_mode_name(kamikaze)
	hud.focus_mode_button()


func _detonate() -> void:
	if kamikaze and _flying:
		drone.trigger("Detonated")


## Shows the hit from outside, then sends the next drone or ends the mission.
func _on_detonated() -> void:
	_flying = false
	_between_drones = true
	var hits := strike.detonate(drone.position, drone.impact_velocity)
	var text := "MISSED"
	if hits == 1:
		text = "TARGET DESTROYED"
	elif hits > 1:
		text = "%d TARGETS DESTROYED" % hits
	if hits == 0 and strike.hull <= 0.0:
		text = "SHOT DOWN"
	hud.show_notice(text, 2.2)
	_attempt += 1
	var attempt := _attempt
	await get_tree().create_timer(2.4).timeout
	# Restarting, or changing map or mode, in the meantime cancels this.
	if attempt != _attempt or not _between_drones or not kamikaze:
		return
	_between_drones = false
	if strike.is_over():
		strike.finish()
		return
	strike.next_drone()
	drone.reset()
	_start_flight()
	hud.show_notice("DRONE %d OF %d" % [FpvStrike.DRONES - strike.drones_left + 1, FpvStrike.DRONES], 1.6)


func _on_mission_over(won: bool) -> void:
	var best := hud.keep_best_score(MAPS[map_index], strike.score)
	var title := "ALL TARGETS DESTROYED" if won else "OUT OF DRONES"
	_end_flight(title, "Destroyed %d of %d    Score %d    Best %d" % [strike.destroyed, strike.targets.size(), strike.score, best], "CLICK TO PLAY AGAIN")
