class_name FpvHud
extends CanvasLayer

## OSD, analog feed overlay, start/pause menus, and mobile virtual sticks.

signal flight_started()
signal flight_paused()
signal reset_requested()
signal mode_toggled()
signal quality_changed(quality: int)
signal map_toggled()
signal kamikaze_toggled()
signal stick_left_changed(value: Vector2)
signal stick_right_changed(value: Vector2)

const SETTINGS_PATH := "user://settings.cfg"

var drone: FpvDrone
var quality: int = 0  # 0 = High, 1 = Mid range, 2 = Low end, 3 = Mobile
var touch_mode: bool = false

var analog_fx: ColorRect
var osd: FpvOsd
var start_overlay: Control
var pause_overlay: Control
var _start_button: Button
var _pause_title: Label
var _pause_subtitle: Label
var _pause_button: Button
var _map_buttons: Array[Button] = []
var _mode_buttons: Array[Button] = []
var _physics_panel: PanelContainer
var _sliders := {}
var _static_on: bool = false
var _static_left: float = 0.0
var _settings := ConfigFile.new()
var stick_left: TouchStick
var stick_right: TouchStick


func _ready() -> void:
	_settings.load(SETTINGS_PATH)
	# Auto-detect mobile on first run; saved preference wins on later runs.
	var saved: Variant = _settings.get_value("display", "quality", -1)
	if saved != null and int(saved) >= 0:
		quality = int(saved)
	elif OS.has_feature("web"):
		quality = 3
	else:
		quality = 0
	_build_analog_fx()
	_build_osd()
	_build_sticks()
	_build_overlays()
	set_quality(quality)


func set_drone(p_drone: FpvDrone, lens: FpvLens) -> void:
	drone = p_drone
	osd.lens = lens
	osd.set_drone(drone)
	_build_physics_panel()


func set_map_name(map_name: String) -> void:
	for button in _map_buttons:
		button.text = "MAP: " + map_name


func set_mode_name(kamikaze: bool) -> void:
	for button in _mode_buttons:
		button.text = "MODE: " + ("KAMIKAZE" if kamikaze else "NORMAL")


func focus_mode_button() -> void:
	_mode_buttons[0].grab_focus()


## Remembers the best kamikaze score per map.
func keep_best_score(map_name: String, score: int) -> int:
	var best := maxi(score, _settings.get_value("kamikaze", map_name, 0))
	_settings.set_value("kamikaze", map_name, best)
	_settings.save(SETTINGS_PATH)
	return best


func focus_map_button() -> void:
	_map_buttons[0].grab_focus()


func toggle_analog_fx() -> void:
	_static_on = not _static_on
	analog_fx.visible = _static_on


## Short burst of picture noise when the drone is hit.
func flash_static(seconds: float) -> void:
	_static_left = maxf(_static_left, seconds)


func _process(delta: float) -> void:
	_static_left = maxf(0.0, _static_left - delta)
	analog_fx.visible = _static_on or _static_left > 0.0
	(analog_fx.material as ShaderMaterial).set_shader_parameter("static_amount", 0.45 if _static_left > 0.0 else 0.055)


func set_quality(q: int) -> void:
	quality = clampi(q, 0, 3)
	_settings.set_value("display", "quality", quality)
	_settings.save(SETTINGS_PATH)
	if stick_left != null and stick_right != null:
		var show_sticks := touch_mode or quality >= 2
		stick_left.visible = show_sticks
		stick_right.visible = show_sticks
	quality_changed.emit(quality)


func set_touch_mode(enabled: bool) -> void:
	touch_mode = enabled
	set_quality(quality)


func show_start(show: bool) -> void:
	start_overlay.visible = show
	if show:
		_start_button.grab_focus()  # so a controller can work the menu
		pause_overlay.visible = false
	elif _physics_panel != null:
		_physics_panel.visible = false


func show_pause(show: bool) -> void:
	pause_overlay.visible = show
	if not show and _physics_panel != null:
		_physics_panel.visible = false
	if show:
		_pause_button.grab_focus()
		start_overlay.visible = false


func set_pause_text(title: String, subtitle: String, button_text: String) -> void:
	_pause_title.text = title
	_pause_subtitle.text = subtitle
	_pause_button.text = button_text


func is_menu_open() -> bool:
	return start_overlay.visible or pause_overlay.visible


func show_notice(text: String, duration: float = 1.5) -> void:
	osd.show_notice(text, duration)


func format_time(t: float) -> String:
	return osd.format_time(t)


func _build_analog_fx() -> void:
	analog_fx = ColorRect.new()
	analog_fx.name = "AnalogFX"
	analog_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	analog_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := load("res://shaders/analog_fx.gdshader") as Shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	analog_fx.material = mat
	analog_fx.visible = false
	add_child(analog_fx)


func _build_osd() -> void:
	osd = FpvOsd.new()
	osd.name = "Osd"
	osd.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(osd)


func _build_sticks() -> void:
	stick_left = TouchStick.new()
	stick_left.name = "StickLeft"
	stick_left.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	stick_left.offset_left = 24
	stick_left.offset_top = -250
	stick_left.offset_right = 244
	stick_left.offset_bottom = -20
	stick_left.vector_changed.connect(func(v: Vector2): stick_left_changed.emit(v))
	add_child(stick_left)

	stick_right = TouchStick.new()
	stick_right.name = "StickRight"
	stick_right.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	stick_right.offset_left = -244
	stick_right.offset_top = -250
	stick_right.offset_right = -24
	stick_right.offset_bottom = -20
	stick_right.vector_changed.connect(func(v: Vector2): stick_right_changed.emit(v))
	add_child(stick_right)


func _build_overlays() -> void:
	start_overlay = _make_menu("FPV // WEB", "Godot 4 WebGL2 Drone Simulator", "CLICK TO FLY")
	start_overlay.name = "StartOverlay"
	add_child(start_overlay)
	_start_button = start_overlay.find_child("StartButton", true, false) as Button

	pause_overlay = _make_menu("PAUSED", "Pointer lock released", "CLICK TO RESUME")
	pause_overlay.name = "PauseOverlay"
	add_child(pause_overlay)
	_pause_title = pause_overlay.find_child("Title", true, false) as Label
	_pause_subtitle = pause_overlay.find_child("Subtitle", true, false) as Label
	_pause_button = pause_overlay.find_child("StartButton", true, false) as Button
	pause_overlay.visible = false


func _make_menu(title: String, subtitle: String, button_text: String) -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.07, 0.11, 0.82)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.offset_left = -320
	box.offset_right = 320
	box.offset_top = -275
	box.offset_bottom = 275
	box.add_theme_constant_override("separation", 14)
	root.add_child(box)

	var title_label := _label(title, 40, Color(0.16, 0.92, 0.85))
	title_label.name = "Title"
	box.add_child(title_label)
	var subtitle_label := _label(subtitle, 18, Color(0.78, 0.86, 0.92))
	subtitle_label.name = "Subtitle"
	box.add_child(subtitle_label)

	var help := _label(
		"W / S = lean forward / back    A / D = lean left / right    MOUSE = turn and aim up / down\n"
		+ "SPACE / C = climb / sink    SHIFT = boost    Let go to brake and hover\n"
		+ "Controller: left stick = climb + turn    right stick = lean    RB = boost\n"
		+ "F / Y = controls: ANGLE (real drone, self-levels), ACRO (expert), EASY (no tilting)\n"
		+ "R / BACK = restart    ESC / START = pause    H = analog static\n"
		+ "Race: fly through the CYAN gates.    Free roam: go anywhere.\n"
		+ "Kamikaze: put the crosshair on a target and fly into it. They shoot back, so keep moving\n"
		+ "and use cover. G / X = detonate early.",
		14,
		Color(0.65, 0.74, 0.82)
	)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(help)

	var start_btn := Button.new()
	start_btn.name = "StartButton"
	start_btn.text = button_text
	start_btn.custom_minimum_size = Vector2(260, 54)
	start_btn.pressed.connect(func(): flight_started.emit())
	box.add_child(start_btn)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)

	for tier in [["HIGH", 0], ["MID", 1], ["LOW", 2], ["MOBILE", 3]]:
		var btn := Button.new()
		btn.text = "Quality: " + str(tier[0])
		btn.pressed.connect(func(q: int): set_quality(q), tier[1])
		row.add_child(btn)

	var mode_btn := Button.new()
	mode_btn.text = "CONTROLS (F)"
	mode_btn.pressed.connect(func(): mode_toggled.emit())
	row.add_child(mode_btn)

	var reset_btn := Button.new()
	reset_btn.text = "Reset Drone"
	reset_btn.pressed.connect(func(): reset_requested.emit())
	row.add_child(reset_btn)

	var row2 := HBoxContainer.new()
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	row2.add_theme_constant_override("separation", 12)
	box.add_child(row2)
	var map_btn := Button.new()
	map_btn.pressed.connect(func(): map_toggled.emit())
	row2.add_child(map_btn)
	_map_buttons.append(map_btn)
	var kamikaze_btn := Button.new()
	kamikaze_btn.pressed.connect(func(): kamikaze_toggled.emit())
	row2.add_child(kamikaze_btn)
	_mode_buttons.append(kamikaze_btn)
	var physics_btn := Button.new()
	physics_btn.text = "PHYSICS SETTINGS"
	physics_btn.pressed.connect(_toggle_physics_panel)
	row2.add_child(physics_btn)

	return root


func _toggle_physics_panel() -> void:
	if _physics_panel.visible:
		close_physics_panel()
	else:
		_physics_panel.visible = true
		_sliders["gravity_scale"].grab_focus()


func close_physics_panel() -> void:
	if not _physics_panel.visible:
		return
	_physics_panel.visible = false
	_settings.save(SETTINGS_PATH)
	(_start_button if start_overlay.visible else _pause_button).grab_focus()


## Goes through the slider so the panel stays in step and the value is kept.
func set_camera_tilt(degrees: float) -> void:
	_sliders["camera_tilt_deg"].value = degrees
	_settings.save(SETTINGS_PATH)


## Sliders for everything in FpvDrone.TUNING. Changes apply at once and are saved.
func _build_physics_panel() -> void:
	var file := _settings
	file.load(SETTINGS_PATH)
	_physics_panel = PanelContainer.new()
	_physics_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_physics_panel.offset_left = -330
	_physics_panel.offset_right = -20
	_physics_panel.offset_top = -270
	_physics_panel.offset_bottom = 270
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.08, 0.94)
	style.set_content_margin_all(16)
	_physics_panel.add_theme_stylebox_override("panel", style)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	_physics_panel.add_child(list)
	list.add_child(_label("PHYSICS", 18, Color(0.16, 0.92, 0.85)))

	var sliders: Array[HSlider] = []
	var defaults: Array[float] = []
	for item: Array in FpvDrone.TUNING:
		var key: String = item[0]
		defaults.append(drone.get(key))
		var line := HBoxContainer.new()
		list.add_child(line)
		var caption := _label(item[1], 13, Color(0.78, 0.86, 0.92))
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(caption)
		var number := _label("", 13, Color(0.16, 0.92, 0.85))
		line.add_child(number)
		var slider := HSlider.new()
		slider.min_value = item[2]
		slider.max_value = item[3]
		slider.step = item[4]
		list.add_child(slider)
		slider.value_changed.connect(func(value: float):
			drone.set(key, value)
			number.text = str(snappedf(value, 0.001))
			file.set_value("physics", key, value)
		)
		slider.drag_ended.connect(func(_changed: bool): file.save(SETTINGS_PATH))
		slider.value = file.get_value("physics", key, defaults[-1])
		number.text = str(snappedf(slider.value, 0.001))
		sliders.append(slider)
		_sliders[key] = slider
	var reset := Button.new()
	reset.text = "Back to defaults"
	reset.pressed.connect(func():
		for i in sliders.size():
			sliders[i].value = defaults[i]
		file.save(SETTINGS_PATH)
	)
	list.add_child(reset)
	_physics_panel.visible = false
	add_child(_physics_panel)


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
