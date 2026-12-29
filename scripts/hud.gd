class_name FpvHud
extends CanvasLayer

## OSD, analog feed overlay, start/pause menus, and the touch controls.

signal flight_started()
signal flight_paused()
signal reset_requested()
signal mode_toggled()
signal quality_changed(quality: int)
signal soldiers_changed(armed: bool)
signal map_toggled()
signal kamikaze_toggled()
signal lessons_toggled()
signal time_toggled()

const SETTINGS_PATH := "user://settings.cfg"
const QUALITY_NAMES := ["HIGH", "MID", "LOW", "MOBILE"]
const CONTROLS := [
	["Lean / move", "W  A  S  D"],
	["Turn", "Mouse  or  Q / E"],
	["Aim up / down", "Mouse"],
	["Climb / sink", "Space / C"],
	["Boost", "Shift"],
	["Night vision", "V"],
	["Detonate (kamikaze)", "G"],
	["Flight mode", "F"],
	["Restart", "R"],
	["Pause", "Esc"],
	["Skip a lesson", "N"],
	["Analog static", "H"],
]
## The first rows in ACRO: the left hand is the left stick, the right hand the right one.
const ACRO_CONTROLS := [
	["Throttle", "W / S"],
	["Yaw (turn)", "A / D"],
	["Pitch (tip)", "Mouse  or  Up / Down"],
	["Roll (tilt)", "Mouse  or  Left / Right"],
]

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
var _time_buttons: Array[Button] = []
var _lesson_buttons: Array[Button] = []
var _diagrams: Array[FpvPadDiagram] = []
var _key_cells: Array[Label] = []  # the rows that ACRO changes
var _flight_buttons: Array[Button] = []
var _quality_buttons: Array[Button] = []
var soldiers_armed: bool = true
var _soldier_button: Button
var lessons: FpvLessons
var _card: FpvLessonCard
var _physics_panel: PanelContainer
var _sliders := {}
var _physics_defaults := {}
var _save_button: Button
var _static_on: bool = false
var _static_left: float = 0.0
var _settings := ConfigFile.new()
var touch: FpvTouchControls


func _ready() -> void:
	if _settings.load(SETTINGS_PATH) != OK:
		# Settings from when the game was called FPV Web.
		_settings.load(OS.get_user_data_dir().get_base_dir().path_join("FPV Web/settings.cfg"))
	# Auto-detect mobile on first run; saved preference wins on later runs.
	var saved: Variant = _settings.get_value("display", "quality", -1)
	if saved != null and int(saved) >= 0:
		quality = int(saved)
	elif OS.has_feature("mobile"):
		quality = 3
	else:
		quality = 0
	soldiers_armed = bool(_settings.get_value("game", "soldiers_armed", true))
	_build_analog_fx()
	_build_osd()
	touch = FpvTouchControls.new()
	touch.name = "TouchControls"
	touch.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch.visible = false
	add_child(touch)
	_card = FpvLessonCard.new()
	_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_card)
	_build_overlays()
	set_quality(quality)


func set_drone(p_drone: FpvDrone, lens: FpvLens) -> void:
	drone = p_drone
	touch.control = drone.control
	for diagram in _diagrams:
		diagram.drone = drone
	osd.lens = lens
	osd.set_drone(drone)
	_build_physics_panel()


func set_map_name(map_name: String) -> void:
	for button in _map_buttons:
		button.text = "MAP: " + map_name


func set_mode_name(kamikaze: bool) -> void:
	for button in _mode_buttons:
		button.text = "MODE: " + ("KAMIKAZE" if kamikaze else "NORMAL")


func set_time_name(night: bool) -> void:
	for button in _time_buttons:
		button.text = "TIME: " + ("NIGHT" if night else "DAY")


func set_lessons(p_lessons: FpvLessons) -> void:
	lessons = p_lessons
	osd.lessons = lessons
	_card.lessons = lessons
	touch.lessons = lessons
	update_lesson_buttons()


## New pilots are pointed at the lessons until they have finished them once.
func update_lesson_buttons() -> void:
	var text := "FLYING LESSONS" if _settings.get_value("lessons", "done", false) else "NEW HERE?  START WITH THE FLYING LESSONS"
	for button in _lesson_buttons:
		button.text = "LEAVE THE LESSONS" if lessons.active else text


func keep_lessons_done() -> void:
	_settings.set_value("lessons", "done", true)
	_settings.save(SETTINGS_PATH)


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
	osd.visible = not is_menu_open() and not (osd.lens != null and osd.lens.signal_loss.is_dead)
	touch.visible = touch_mode and not is_menu_open() and not drone.control.pad_used
	touch.kamikaze = drone.strike != null
	_update_margins()
	_card.visible = lessons != null and lessons.active and not lessons.is_finished and not is_menu_open()
	_static_left = maxf(0.0, _static_left - delta)
	analog_fx.visible = _static_on or _static_left > 0.0
	(analog_fx.material as ShaderMaterial).set_shader_parameter("static_amount", 0.45 if _static_left > 0.0 else 0.055)


func set_quality(q: int) -> void:
	quality = clampi(q, 0, QUALITY_NAMES.size() - 1)
	for button in _quality_buttons:
		button.text = "QUALITY: " + QUALITY_NAMES[quality]
	quality_changed.emit(quality)


## The player's own choice, kept for next time.
func _toggle_soldiers() -> void:
	soldiers_armed = not soldiers_armed
	_settings.set_value("game", "soldiers_armed", soldiers_armed)
	_settings.save(SETTINGS_PATH)
	_name_soldiers()
	soldiers_changed.emit(soldiers_armed)


func _name_soldiers() -> void:
	_soldier_button.text = "SOLDIERS: " + ("SHOOT" if soldiers_armed else "HIDE ONLY")


func _next_quality() -> void:
	set_quality((quality + 1) % QUALITY_NAMES.size())
	_settings.set_value("display", "quality", quality)
	_settings.save(SETTINGS_PATH)


func set_touch_mode(enabled: bool) -> void:
	touch_mode = enabled
	osd.touch = enabled
	_set_action_text(_start_button, _start_button.text)
	_set_action_text(_pause_button, _pause_button.text)
	for menu: Control in [start_overlay, pause_overlay]:
		menu.find_child("KeyboardTab", true, false).visible = not enabled
		menu.find_child("TouchTab", true, false).visible = enabled
		menu.find_child("BackTab", true, false).visible = enabled
		menu.find_child("BackButton", true, false).visible = not enabled
		# Fingers need bigger buttons.
		for button: Button in menu.find_children("*", "Button", true, false):
			button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, 58.0) if enabled else button.get_meta("height", 36.0)


func _set_action_text(button: Button, text: String) -> void:
	button.text = text.replace("CLICK", "TAP") if touch_mode else text.replace("TAP", "CLICK")


## Keeps the corners clear of a notch or rounded screen edges.
func _update_margins() -> void:
	if not OS.has_feature("mobile"):
		return
	var safe := DisplayServer.get_display_safe_area()
	var whole := DisplayServer.window_get_size()
	if whole.x <= 0:
		return
	var zoom := osd.size.x / float(whole.x)
	osd.margins = Vector2(maxf(safe.position.x, 0.0), maxf(whole.x - safe.end.x, 0.0)) * zoom
	touch.margins = osd.margins


func show_start(show: bool) -> void:
	_show_settings(start_overlay, false)
	start_overlay.visible = show
	if show:
		_start_button.grab_focus()  # so a controller can work the menu
		pause_overlay.visible = false
	elif _physics_panel != null:
		_physics_panel.visible = false


func show_pause(show: bool) -> void:
	_show_settings(pause_overlay, false)
	pause_overlay.visible = show
	if not show and _physics_panel != null:
		_physics_panel.visible = false
	if show:
		_pause_button.grab_focus()
		start_overlay.visible = false


func set_pause_text(title: String, subtitle: String, button_text: String) -> void:
	_pause_title.text = title
	_pause_subtitle.text = subtitle
	_set_action_text(_pause_button, button_text)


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


func _build_overlays() -> void:
	start_overlay = _make_menu("RUSHWING", "FPV drone flying", "CLICK TO FLY")
	start_overlay.name = "StartOverlay"
	add_child(start_overlay)
	_start_button = start_overlay.find_child("StartButton", true, false) as Button
	start_overlay.find_child("RestartButton", true, false).visible = false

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
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.offset_left = -320
	box.offset_right = 320
	box.offset_top = -290
	box.offset_bottom = 290
	box.add_theme_constant_override("separation", 14)
	root.add_child(box)

	var title_label := _label(title, 40, Color(0.16, 0.92, 0.85))
	title_label.name = "Title"
	box.add_child(title_label)
	var subtitle_label := _label(subtitle, 18, Color(0.78, 0.86, 0.92))
	subtitle_label.name = "Subtitle"
	box.add_child(subtitle_label)

	var start_btn := Button.new()
	start_btn.name = "StartButton"
	start_btn.text = button_text
	start_btn.custom_minimum_size = Vector2(260, 54)
	start_btn.set_meta("height", 54.0)
	start_btn.pressed.connect(func(): flight_started.emit())
	box.add_child(start_btn)

	var lesson_btn := Button.new()
	lesson_btn.custom_minimum_size.y = 40
	lesson_btn.set_meta("height", 40.0)
	lesson_btn.pressed.connect(func(): lessons_toggled.emit())
	box.add_child(lesson_btn)
	_lesson_buttons.append(lesson_btn)

	var row := _button_row(box)
	_map_buttons.append(_button(row, "", func(): map_toggled.emit()))
	_mode_buttons.append(_button(row, "", func(): kamikaze_toggled.emit()))
	_time_buttons.append(_button(row, "", func(): time_toggled.emit()))
	_button(row, "RESTART", func(): reset_requested.emit()).name = "RestartButton"
	_button(row, "SETTINGS", open_settings).name = "SettingsButton"

	box.name = "MenuPage"
	root.add_child(_make_settings_page())
	return root


func _button_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	return row


func _button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 36
	button.pressed.connect(action)
	parent.add_child(button)
	return button


## Controls, flight mode, picture quality and physics, kept off the main menu.
func _make_settings_page() -> Control:
	var page := VBoxContainer.new()
	page.name = "SettingsPage"
	page.set_anchors_preset(Control.PRESET_CENTER)
	page.offset_left = -400
	page.offset_right = 400
	page.offset_top = -340
	page.offset_bottom = 340
	page.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_theme_constant_override("separation", 12)
	page.visible = false
	page.add_child(_label("SETTINGS", 28, Color(0.16, 0.92, 0.85)))

	var row := _button_row(page)
	_flight_buttons.append(_button(row, "", func(): mode_toggled.emit()))
	_quality_buttons.append(_button(row, "", _next_quality))
	_soldier_button = _button(row, "", _toggle_soldiers)
	_name_soldiers()
	_button(row, "PHYSICS", _toggle_physics_panel)

	var tabs := _button_row(page)
	_button(tabs, "KEYBOARD", _show_controls.bind("Keyboard")).name = "KeyboardTab"
	_button(tabs, "TOUCH", _show_controls.bind("Touch")).name = "TouchTab"
	_button(tabs, "CONTROLLER", _show_controls.bind("Pad")).name = "PadTab"
	for tab: Button in tabs.get_children():
		tab.toggle_mode = true
		tab.custom_minimum_size.x = 150.0
	var back_tab := _button(tabs, "BACK", close_settings)
	back_tab.name = "BackTab"
	back_tab.custom_minimum_size.x = 150.0

	# Same height for both, so nothing jumps when switching.
	var both := CenterContainer.new()
	both.custom_minimum_size = Vector2(800.0, 450.0)
	page.add_child(both)
	var grid := GridContainer.new()
	grid.name = "KeyboardControls"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 70)
	grid.add_theme_constant_override("v_separation", 7)
	both.add_child(grid)
	for line: Array in CONTROLS:
		for column in 2:
			var cell := _label(line[column], 15, Color(0.94, 0.95, 0.95) if column == 1 else Color(0.70, 0.76, 0.80))
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			grid.add_child(cell)
			if CONTROLS.find(line) < ACRO_CONTROLS.size():
				_key_cells.append(cell)
	var diagram := FpvPadDiagram.new()
	diagram.name = "PadControls"
	both.add_child(diagram)
	_diagrams.append(diagram)
	var phone := FpvTouchDiagram.new()
	phone.name = "TouchControls"
	both.add_child(phone)
	_diagrams.append(phone)
	_button(page, "BACK", close_settings).name = "BackButton"
	return page


func _open_menu() -> Control:
	return start_overlay if start_overlay.visible else pause_overlay


## which: "Keyboard", "Touch" or "Pad"
func _show_controls(which: String) -> void:
	var menu := _open_menu()
	for kind: String in ["Keyboard", "Touch", "Pad"]:
		menu.find_child(kind + "Controls", true, false).visible = kind == which
		menu.find_child(kind + "Tab", true, false).set_pressed_no_signal(kind == which)


func is_settings_open() -> bool:
	return is_menu_open() and _open_menu().get_node("SettingsPage").visible


func open_settings() -> void:
	_show_settings(_open_menu(), true)
	_show_controls("Pad" if drone.control.pad_used else ("Touch" if touch_mode else "Keyboard"))
	_focus_back()


func _focus_back() -> void:
	_open_menu().find_child("BackTab" if touch_mode else "BackButton", true, false).grab_focus()


func close_settings() -> void:
	close_physics_panel()
	_show_settings(_open_menu(), false)
	_open_menu().find_child("SettingsButton", true, false).grab_focus()


func _show_settings(menu: Control, on: bool) -> void:
	menu.get_node("SettingsPage").visible = on
	menu.get_node("MenuPage").visible = not on


func saved_flight_mode() -> String:
	return _settings.get_value("game", "flight_mode", "ANGLE")


func keep_flight_mode(mode_name: String) -> void:
	_settings.set_value("game", "flight_mode", mode_name)
	_settings.save(SETTINGS_PATH)


func set_flight_mode(mode_name: String) -> void:
	for button in _flight_buttons:
		button.text = "FLIGHT MODE: " + mode_name
	touch.mode = mode_name
	var rows := ACRO_CONTROLS if mode_name == "ACRO" else CONTROLS
	for i in _key_cells.size():
		var row := i % (ACRO_CONTROLS.size() * 2)  # the page exists twice
		_key_cells[i].text = rows[row / 2][row % 2]


func _toggle_physics_panel() -> void:
	if _physics_panel.visible:
		close_physics_panel()
	else:
		_physics_panel.visible = true
		_sliders["gravity_scale"].grab_focus()


func is_physics_open() -> bool:
	return _physics_panel.visible


func close_physics_panel() -> void:
	if not _physics_panel.visible:
		return
	_physics_panel.visible = false
	_focus_back()


## Goes through the slider so the panel stays in step and the value is kept.
func set_camera_tilt(degrees: float) -> void:
	_sliders["camera_tilt_deg"].value = degrees
	_settings.set_value("physics", "camera_tilt_deg", _sliders["camera_tilt_deg"].value)
	_settings.save(SETTINGS_PATH)
	_update_save_button()


## Keeps the current physics for the next time the game starts.
func _save_physics() -> void:
	for key: String in _sliders:
		_settings.set_value("physics", key, _sliders[key].value)
	_settings.save(SETTINGS_PATH)
	_update_save_button()


func _update_save_button() -> void:
	var changed := false
	for key: String in _sliders:
		var kept: float = _settings.get_value("physics", key, _physics_defaults[key])
		changed = changed or not is_equal_approx(kept, _sliders[key].value)
	_save_button.text = "SAVE" if changed else "SAVED"


## Sliders for everything in FpvDrone.TUNING. Changes apply at once, SAVE keeps them.
func _build_physics_panel() -> void:
	var file := _settings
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
	var head := HBoxContainer.new()
	list.add_child(head)
	var title := _label("PHYSICS", 18, Color(0.16, 0.92, 0.85))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var reset := Button.new()
	reset.name = "DefaultsButton"
	reset.text = "Defaults"
	reset.flat = true
	reset.add_theme_font_size_override("font_size", 13)
	reset.add_theme_color_override("font_color", Color(0.70, 0.76, 0.80))
	reset.pressed.connect(func():
		for key: String in _sliders:
			_sliders[key].value = _physics_defaults[key]
	)
	head.add_child(reset)
	_save_button = Button.new()
	_save_button.custom_minimum_size.y = 36
	_save_button.pressed.connect(_save_physics)

	for item: Array in FpvDrone.TUNING:
		var key: String = item[0]
		_physics_defaults[key] = drone.get(key)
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
			_update_save_button()
		)
		slider.value = file.get_value("physics", key, _physics_defaults[key])
		number.text = str(snappedf(slider.value, 0.001))
		_sliders[key] = slider
	_update_save_button()
	list.add_child(_save_button)
	_physics_panel.visible = false
	add_child(_physics_panel)


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
