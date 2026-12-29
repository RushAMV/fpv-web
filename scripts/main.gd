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
var lessons: FpvLessons

var night: bool = false
var goggles: bool = false  # night vision
var wreck: FpvWreck
var _flying: bool = false
var _touch_mode: bool = false
var _loading: bool = false
var _between_drones: bool = false
var _attempt: int = 0
var _crash_reason: String = ""
var _had_pointer_lock: bool = false
var _mode_before: Array[bool] = [true, false]  # angle_mode, easy


func _ready() -> void:
	# Laptops can have a touchscreen too, so those only switch when it is touched.
	_touch_mode = OS.has_feature("mobile")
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
	drone.guard = strike
	add_child(strike)
	strike.mission_over.connect(_on_mission_over)
	strike.drone_hit.connect(func(damage: float):
		control.rumble(0.5, minf(damage / 40.0, 1.0), 0.15)
		hud.flash_static(0.12 + damage * 0.006)
	)

	wreck = FpvWreck.new()
	wreck.name = "Wreck"
	wreck.drone = drone
	wreck.effects = strike
	add_child(wreck)

	lessons = FpvLessons.new()
	lessons.name = "Lessons"
	lessons.drone = drone
	lessons.control = control
	add_child(lessons)
	lessons.step_done.connect(func(_index: int):
		control.rumble(0.35, 0.0, 0.1)
	)
	lessons.finished.connect(func():
		hud.keep_lessons_done()
		_end_flight("YOU CAN FLY", "All lessons finished. The factory course is next.", "GO TO THE FACTORY")
	)

	lens = FpvLens.new()
	lens.name = "Lens"
	add_child(lens)
	lens.drone = drone

	hud = FpvHud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.set_drone(drone, lens)
	hud.set_lessons(lessons)
	hud.set_map_name(MAPS[map_index])
	_set_touch_mode(_touch_mode)
	if default_mobile_quality:
		hud.set_quality(3)
	_apply_quality(hud.quality)
	hud.show_start(true)

	hud.touch.pause_pressed.connect(_pause_flight)
	hud.touch.restart_pressed.connect(_restart)
	hud.touch.skip_pressed.connect(func():
		if _flying:
			lessons.skip()
	)
	hud.touch.detonate_pressed.connect(_detonate)
	hud.flight_started.connect(_start_flight)
	hud.flight_paused.connect(_resume_flight)
	hud.reset_requested.connect(_reset_drone)
	hud.mode_toggled.connect(_toggle_mode)
	hud.quality_changed.connect(_apply_quality)
	hud.soldiers_changed.connect(func(_on: bool): _post_soldiers())
	hud.map_toggled.connect(_next_map)
	hud.kamikaze_toggled.connect(_toggle_kamikaze)
	hud.lessons_toggled.connect(_toggle_lessons)
	hud.set_mode_name(false)
	hud.set_time_name(night)
	hud.time_toggled.connect(_toggle_night)
	hud.touch.goggles_pressed.connect(_toggle_goggles)
	var kept := hud.saved_flight_mode()
	drone.angle_mode = kept != "ACRO"
	drone.easy = kept == "EASY"
	hud.set_flight_mode(drone.mode_name())
	hud.touch.mode_pressed.connect(_toggle_mode)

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
		if lessons.active:
			control.rumble(0.8, 1.0, 0.4)
			_retry_lesson()
			return
		control.rumble(0.8, 1.0, 0.4)
		_show_crash(reason)
	)
	drone.gate_passed.connect(func(index: int, total: int):
		world.set_active_gate(index % total)
		control.rumble(0.35, 0.0, 0.1)
		hud.show_notice("GATE %d / %d" % [index, total], 1.0)
	)
	drone.lap_completed.connect(func(lap: float, best: float):
		if lessons.active:
			lessons.gates_done()
			return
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
	if (what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED) and _flying:
		_pause_flight()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# Android back: pause, then leave the settings, then the game.
		if _flying:
			_pause_flight()
		elif hud.is_settings_open():
			_menu_back()
		elif not _between_drones:
			get_tree().quit()


func _set_touch_mode(enabled: bool) -> void:
	_touch_mode = enabled
	lessons.touch = enabled
	control.touch_used = enabled
	hud.set_touch_mode(enabled)


func _input(event: InputEvent) -> void:
	if not _touch_mode and event is InputEventScreenTouch:
		_set_touch_mode(true)
	elif _touch_mode and event is InputEventKey and event.pressed and not OS.has_feature("mobile"):
		_set_touch_mode(false)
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
			JOY_BUTTON_LEFT_SHOULDER:
				if _flying:
					_toggle_goggles()
			JOY_BUTTON_X:
				_detonate()
			JOY_BUTTON_BACK:
				_restart()
			JOY_BUTTON_DPAD_RIGHT:
				if _flying:
					lessons.skip()
			JOY_BUTTON_B:
				_menu_back()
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
			KEY_V:
				_toggle_goggles()
			KEY_G:
				_detonate()
			KEY_N:
				if _flying:
					lessons.skip()
			KEY_R:
				_restart()
			KEY_H:
				hud.toggle_analog_fx()
			KEY_ESCAPE:
				if _flying:
					_pause_flight()
				else:
					_menu_back()


## Closes the physics panel first, then the settings page.
func _menu_back() -> void:
	if not hud.is_settings_open():
		return
	if hud.is_physics_open():
		hud.close_physics_panel()
	else:
		hud.close_settings()


func _unhandled_input(event: InputEvent) -> void:
	# Browsers only grant Pointer Lock / AudioContext from a genuine input event.
	# _unhandled_input runs synchronously within that event, and ignores clicks
	# consumed by menu buttons (so quality/reset buttons don't start the flight).
	if wreck.active and _between_drones and not event.is_echo() and _is_activation(event):
		_start_flight()
	elif hud.is_menu_open() and not hud.is_settings_open() and _is_activation(event):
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


## Plays the crash from outside before the menu comes up. A click skips the rest.
func _show_crash(reason: String) -> void:
	_flying = false
	_between_drones = true
	_crash_reason = reason
	drone.disarm()
	if reason.begins_with("Signal lost"):
		wreck.clear()
		lens.signal_loss.lose()
	else:
		lens.signal_loss.glitch()
		wreck.begin()
	_attempt += 1
	var attempt := _attempt
	await get_tree().create_timer(3.2 if wreck.active else 1.5).timeout
	if attempt == _attempt:
		_finish_crash()


func _finish_crash() -> void:
	if not _between_drones or kamikaze or lessons.active:
		return
	_attempt += 1
	_between_drones = false
	_end_flight("CRASHED", _crash_reason, "CLICK TO RESTART")


func _start_flight() -> void:
	if wreck.active and _between_drones and wreck.time > 0.7:
		_finish_crash()
		return
	if _flying or _loading or _between_drones:
		return
	if lessons.is_finished:
		_toggle_lessons()
		return
	if drone.crashed_state and world.free_roam and not kamikaze:
		drone.respawn()
	elif drone.crashed_state or drone.battery <= 0.0:
		_reset_drone()
	wreck.clear()
	hud.show_start(false)
	hud.show_pause(false)
	_flying = true
	drone.arm()
	if _touch_mode:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		control.mouse_look_enabled = false
		_had_pointer_lock = false  # nothing to lose on a touchscreen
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
	wreck.clear()
	_attempt += 1
	if lessons.active:
		lessons.restart_step()
	else:
		drone.reset()
	_between_drones = false
	lens.signal_loss.clear()
	if kamikaze:
		strike.begin(world)
	world.set_active_gate(0)
	_flying = false
	drone.disarm()
	hud.show_pause(false)
	hud.show_start(true)
	if not lessons.active:
		hud.show_notice("DRONE RESET", 1.5)


func _restart() -> void:
	var resume := _flying or _between_drones or drone.crashed_state or drone.battery <= 0.0
	_reset_drone()
	if resume:
		_start_flight()


func _toggle_mode() -> void:
	if lessons.active:
		hud.show_notice("THE LESSONS USE ANGLE MODE", 1.6)
		return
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
	hud.set_flight_mode(drone.mode_name())
	hud.keep_flight_mode(drone.mode_name())
	hud.show_notice("FLIGHT MODE: " + drone.mode_name(), 1.2)


func _toggle_night() -> void:
	if _loading:
		return
	night = not night
	hud.set_time_name(night)
	_apply_quality(hud.quality)
	if night and not goggles:
		_toggle_goggles()
	elif not night and goggles:
		_toggle_goggles()


func _toggle_goggles() -> void:
	goggles = not goggles
	_apply_goggles()
	hud.show_notice("NIGHT VISION " + ("ON" if goggles else "OFF"), 1.2)


func _apply_goggles() -> void:
	world.set_goggles(goggles)


func _apply_quality(q: int) -> void:
	world.set_low_quality(q >= 1)
	world.set_night(night and not lessons.active)
	_apply_goggles()
	lens.set_low_quality(q)
	get_viewport().msaa_3d = Viewport.MSAA_4X if q == 0 else (Viewport.MSAA_2X if q == 1 else Viewport.MSAA_DISABLED)
	get_viewport().scaling_3d_scale = 1.0 if q == 0 else (0.85 if q == 1 else 0.75)
	_post_soldiers()


func _post_soldiers() -> void:
	if world.people != null:
		world.people.strike = strike
		world.people.armed = hud.soldiers_armed


func _make_world() -> FpvWorld:
	if lessons != null and lessons.active:
		return FpvSchool.new()
	match MAPS[map_index]:
		"FACTORY":
			return FpvFactory.new()
		"FREE ROAM":
			return FpvValley.new()
	return FpvWorld.new()


func _next_map() -> void:
	if _loading:
		return
	_close_lessons()
	map_index = (map_index + 1) % MAPS.size()
	await _load_map()
	hud.focus_map_button()


func _load_map() -> void:
	_loading = true
	_flying = false
	_between_drones = false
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
	if lessons.active:
		lessons.begin(world as FpvSchool)
	_loading = false
	_reset_drone()
	hud.set_map_name("FLYING SCHOOL" if lessons.active else MAPS[map_index])
	hud.update_lesson_buttons()
	hud.set_flight_mode(drone.mode_name())


# --- Flying lessons -----------------------------------------------------------

func _toggle_lessons() -> void:
	if _loading:
		return
	if lessons.active:
		if lessons.is_finished:
			map_index = 0
		_close_lessons()
		await _load_map()
		return
	if kamikaze:
		_toggle_kamikaze()
	_mode_before = [drone.angle_mode, drone.easy]
	drone.angle_mode = true
	drone.easy = false
	lessons.active = true
	await _load_map()
	_start_flight()


func _close_lessons() -> void:
	if not lessons.active:
		return
	lessons.stop()
	drone.angle_mode = _mode_before[0]
	drone.easy = _mode_before[1]


## A crash in a lesson only costs a moment.
func _retry_lesson() -> void:
	_flying = false
	_between_drones = true
	hud.show_notice("TRY AGAIN", 1.8)
	lens.signal_loss.glitch()
	wreck.begin()
	_attempt += 1
	var attempt := _attempt
	await get_tree().create_timer(2.2).timeout
	if attempt != _attempt or not _between_drones or not lessons.active:
		return
	_between_drones = false
	lessons.restart_step()
	_start_flight()


# --- Kamikaze mode ------------------------------------------------------------

func _toggle_kamikaze() -> void:
	if _loading:
		return
	if lessons.active:
		_close_lessons()
		await _load_map()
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
	lens.signal_loss.lose()
	if world.people != null:
		world.people.scare(drone.position)
	hud.show_notice(text, 3.0)
	_attempt += 1
	var attempt := _attempt
	await get_tree().create_timer(3.0).timeout
	# Restarting, or changing map or mode, in the meantime cancels this.
	if attempt != _attempt or not _between_drones or not kamikaze:
		return
	_between_drones = false
	if strike.is_over():
		strike.finish()
		return
	strike.next_drone()
	drone.reset()
	lens.signal_loss.link()
	_start_flight()
	hud.show_notice("DRONE %d OF %d" % [FpvStrike.DRONES - strike.drones_left + 1, FpvStrike.DRONES], 1.6)


func _on_mission_over(won: bool) -> void:
	var best := hud.keep_best_score(MAPS[map_index], strike.score)
	var title := "ALL TARGETS DESTROYED" if won else "OUT OF DRONES"
	_end_flight(title, "Destroyed %d of %d    Score %d    Best %d" % [strike.destroyed, strike.targets.size(), strike.score, best], "CLICK TO PLAY AGAIN")
